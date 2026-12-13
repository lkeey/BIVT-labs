#!/usr/bin/env bash
set -euo pipefail

# Run against the disposable CourseworkV2Test database in CI.
login="concurrent-revisions-$$"
sqlcmd() {
  docker exec -e SQLCMDPASSWORD "${COURSEWORK_SQL_CONTAINER:-coursework-sql}" /opt/mssql-tools18/bin/sqlcmd \
    -S localhost -U sa -C -b -I -t 25 -d CourseworkV2Test -Q "$1"
}

sqlcmd "
  INSERT INTO auth.UserAccount (Login, EmailNormalized, PasswordHash)
  VALUES (N'$login', N'$login@example.invalid', 'test-hash');
  DECLARE @UserID bigint = SCOPE_IDENTITY();
  INSERT INTO auth.UserProfile (UserID, DisplayName) VALUES (@UserID, N'Test profile');
  DECLARE @ProfileID bigint = SCOPE_IDENTITY();
  INSERT INTO social.Community (OwnerProfileID, CommunityName) VALUES (@ProfileID, N'Test community');
  DECLARE @CommunityID bigint = SCOPE_IDENTITY();
  EXEC social.usp_PublishPost @ProfileID, @CommunityID, N'First revision';
"

read_post="
  DECLARE @PostID bigint, @ProfileID bigint, @CommunityID bigint;
  SELECT @PostID = p.PostID, @ProfileID = p.AuthorProfileID, @CommunityID = p.CommunityID
  FROM social.Post AS p WITH (NOLOCK)
  JOIN auth.UserProfile AS r ON r.ProfileID = p.AuthorProfileID
  JOIN auth.UserAccount AS u ON u.UserID = r.UserID
  WHERE u.Login = N'$login';
"

sqlcmd "
  $read_post
  BEGIN TRANSACTION;
  EXEC social.usp_PublishPost @ProfileID, @CommunityID, N'Second revision', @PostID OUTPUT;
  -- Signal that the first editor holds the post lock while its transaction stays open.
  EXEC sys.sp_getapplock @Resource = N'$login', @LockMode = 'Exclusive', @LockTimeout = 0;
  DECLARE @Deadline datetime2 = DATEADD(second, 15, SYSDATETIME());
  WHILE NOT EXISTS (SELECT 1 FROM sys.dm_exec_requests WHERE blocking_session_id = @@SPID)
  BEGIN
      IF SYSDATETIME() >= @Deadline
          THROW 51551, N'The second editor did not wait for the first editor.', 1;
      WAITFOR DELAY '00:00:00.100';
  END;
  COMMIT TRANSACTION;
" &
first_writer=$!

sqlcmd "
  DECLARE @Deadline datetime2 = DATEADD(second, 15, SYSDATETIME());
  WHILE APPLOCK_TEST('public', N'$login', 'Shared', 'Session') = 1
  BEGIN
      IF SYSDATETIME() >= @Deadline
          THROW 51552, N'The first editor did not acquire the post lock.', 1;
      WAITFOR DELAY '00:00:00.100';
  END;
  $read_post
  SET LOCK_TIMEOUT 15000;
  EXEC social.usp_PublishPost @ProfileID, @CommunityID, N'Third revision', @PostID OUTPUT;
"
wait "$first_writer"

sqlcmd "
  $read_post
  IF (SELECT COUNT(*) FROM social.PostRevision WHERE PostID = @PostID) <> 3
     OR NOT EXISTS (SELECT 1 FROM social.PostRevision
                    WHERE PostID = @PostID AND RevisionNo = 2 AND Body = N'Second revision')
     OR NOT EXISTS (SELECT 1 FROM social.PostRevision
                    WHERE PostID = @PostID AND RevisionNo = 3 AND Body = N'Third revision')
      THROW 51550, N'Concurrent edits did not retain both revisions.', 1;
  PRINT 'PASS: concurrent editors keep both post revisions';
"

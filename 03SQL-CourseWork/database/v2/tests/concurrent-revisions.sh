#!/usr/bin/env bash
set -euo pipefail

# Run against the disposable CourseworkV2Test database in CI.
sqlcmd() {
  docker exec -e SQLCMDPASSWORD coursework-sql /opt/mssql-tools18/bin/sqlcmd \
    -S localhost -U sa -C -b -I -t 25 -d CourseworkV2Test -Q "$1"
}

sqlcmd "
  INSERT INTO auth.UserAccount (Login, EmailNormalized, PasswordHash)
  VALUES (N'concurrent-revisions', N'concurrent-revisions@example.invalid', 'test-hash');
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
  WHERE u.Login = N'concurrent-revisions';
"

sqlcmd "
  $read_post
  BEGIN TRANSACTION;
  EXEC social.usp_PublishPost @ProfileID, @CommunityID, N'Second revision', @PostID OUTPUT;
  SET CONTEXT_INFO 0x4B445A;
  WHILE NOT EXISTS (SELECT 1 FROM sys.dm_exec_requests WHERE blocking_session_id = @@SPID)
      WAITFOR DELAY '00:00:00.100';
  COMMIT TRANSACTION;
" &
first_writer=$!

sqlcmd "
  WHILE NOT EXISTS (SELECT 1 FROM sys.dm_exec_sessions WHERE SUBSTRING(context_info, 1, 3) = 0x4B445A)
      WAITFOR DELAY '00:00:00.100';
  $read_post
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

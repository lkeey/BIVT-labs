-- КДЗ. Информационная поддержка работы социальной сети
-- SQL Server 2025. Выполните весь файл в режиме SQLCMD из нового подключения.
:ON ERROR EXIT
USE master;
GO

IF @@TRANCOUNT <> 0
    THROW 51601, N'Запустите установку без открытой транзакции.', 1;

SET IMPLICIT_TRANSACTIONS OFF;

IF DB_ID(N'CourseworkDemo') IS NOT NULL
    THROW 51600, N'База CourseworkDemo уже существует. Откройте её для демонстрации.', 1;
GO

CREATE DATABASE CourseworkDemo;
GO
USE CourseworkDemo;
GO

-- BEGIN COURSEWORK SCHEMA
-- 00-schema.sql
-- SQL Server 2025. Apply to a new, empty database.
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
SET ANSI_PADDING ON;
SET ANSI_WARNINGS ON;
SET ARITHABORT ON;
SET CONCAT_NULL_YIELDS_NULL ON;
SET NUMERIC_ROUNDABORT OFF;

IF @@TRANCOUNT <> 0
    THROW 51500, N'Run this schema script without an open transaction.', 1;

BEGIN TRY
    BEGIN TRANSACTION;

    IF DB_ID() <= 4 OR EXISTS (SELECT 1 FROM sys.tables WHERE is_ms_shipped = 0)
        OR SCHEMA_ID(N'auth') IS NOT NULL OR SCHEMA_ID(N'social') IS NOT NULL
        THROW 51500, N'Install the 13-table schema in a new empty user database.', 1;

    EXEC(N'CREATE SCHEMA auth AUTHORIZATION dbo;');
    EXEC(N'CREATE SCHEMA social AUTHORIZATION dbo;');

    CREATE TABLE auth.UserAccount
    (
        UserID bigint IDENTITY(1,1) NOT NULL PRIMARY KEY,
        Login nvarchar(80) NOT NULL UNIQUE,
        EmailNormalized nvarchar(254) NOT NULL UNIQUE,
        PasswordHash varchar(255) NOT NULL,
        AccountStatus varchar(12) NOT NULL DEFAULT ('ACTIVE'),
        CONSTRAINT CK_UserAccount_PasswordHash CHECK (LEN(PasswordHash) > 0),
        CONSTRAINT CK_UserAccount_Status CHECK (AccountStatus IN ('ACTIVE','BLOCKED','DELETED'))
    );

    CREATE TABLE auth.UserProfile
    (
        ProfileID bigint IDENTITY(1,1) NOT NULL PRIMARY KEY,
        UserID bigint NOT NULL REFERENCES auth.UserAccount(UserID),
        DisplayName nvarchar(120) NOT NULL,
        Bio nvarchar(1000) NULL,
        ProfileVisibility varchar(8) NOT NULL DEFAULT ('PUBLIC'),
        LogoID varchar(32) COLLATE Latin1_General_100_BIN2 NULL,
        CONSTRAINT CK_UserProfile_Visibility CHECK (ProfileVisibility IN ('PUBLIC','PRIVATE')),
        CONSTRAINT CK_UserProfile_LogoID CHECK
            (LogoID IS NULL OR (DATALENGTH(LogoID) = 32 AND LogoID NOT LIKE '%[^0-9a-f]%'))
    );

    CREATE TABLE social.Community
    (
        CommunityID bigint IDENTITY(1,1) NOT NULL PRIMARY KEY,
        OwnerProfileID bigint NOT NULL REFERENCES auth.UserProfile(ProfileID),
        CommunityName nvarchar(160) NOT NULL,
        Visibility varchar(8) NOT NULL DEFAULT ('PUBLIC'),
        CONSTRAINT CK_Community_Visibility CHECK (Visibility IN ('PUBLIC','PRIVATE'))
    );

    CREATE TABLE social.MemberOf
    (
        MembershipID bigint IDENTITY(1,1) NOT NULL PRIMARY KEY,
        ProfileID bigint NOT NULL REFERENCES auth.UserProfile(ProfileID),
        CommunityID bigint NOT NULL REFERENCES social.Community(CommunityID),
        [Role] varchar(10) NOT NULL DEFAULT ('MEMBER'),
        MemberStatus varchar(8) NOT NULL DEFAULT ('PENDING'),
        JoinedAt datetime2(3) NOT NULL DEFAULT (SYSUTCDATETIME()),
        EndedAt datetime2(3) NULL,
        CONSTRAINT CK_MemberOf_Role CHECK ([Role] IN ('ADMIN','MODERATOR','MEMBER')),
        CONSTRAINT CK_MemberOf_Status CHECK
            (MemberStatus IN ('PENDING','ACTIVE','BLOCKED','REJECTED','BANNED','LEFT')),
        CONSTRAINT CK_MemberOf_Period CHECK (EndedAt IS NULL OR EndedAt >= JoinedAt),
        CONSTRAINT CK_MemberOf_CurrentState CHECK
            ((MemberStatus IN ('ACTIVE','PENDING','BLOCKED','BANNED') AND EndedAt IS NULL)
             OR (MemberStatus IN ('LEFT','REJECTED') AND EndedAt IS NOT NULL)),
        CONSTRAINT CK_MemberOf_ActiveRole CHECK
            (MemberStatus = 'ACTIVE' OR [Role] = 'MEMBER')
    );

    CREATE TABLE social.Follow
    (
        FollowerProfileID bigint NOT NULL REFERENCES auth.UserProfile(ProfileID),
        FollowedProfileID bigint NOT NULL REFERENCES auth.UserProfile(ProfileID),
        CreatedAt datetime2(3) NOT NULL DEFAULT (SYSUTCDATETIME()),
        CONSTRAINT PK_Follow PRIMARY KEY (FollowerProfileID, FollowedProfileID),
        CONSTRAINT CK_Follow_NotSelf CHECK (FollowerProfileID <> FollowedProfileID)
    );

    CREATE TABLE social.Post
    (
        PostID bigint IDENTITY(1,1) NOT NULL PRIMARY KEY,
        AuthorProfileID bigint NOT NULL REFERENCES auth.UserProfile(ProfileID),
        CommunityID bigint NOT NULL REFERENCES social.Community(CommunityID),
        [Status] varchar(12) NOT NULL DEFAULT ('DRAFT'),
        CreatedAt datetime2(3) NOT NULL DEFAULT (SYSUTCDATETIME()),
        PublishedAt datetime2(3) NULL,
        CONSTRAINT CK_Post_Status CHECK ([Status] IN ('DRAFT','PUBLISHED','HIDDEN','DELETED')),
        CONSTRAINT CK_Post_Publication CHECK
            (([Status] <> 'PUBLISHED' OR PublishedAt IS NOT NULL)
             AND (PublishedAt IS NULL OR PublishedAt >= CreatedAt))
    );

    CREATE TABLE social.PostRevision
    (
        RevisionID bigint IDENTITY(1,1) NOT NULL PRIMARY KEY,
        PostID bigint NOT NULL REFERENCES social.Post(PostID),
        RevisionNo int NOT NULL,
        Body nvarchar(max) NOT NULL,
        ChangedAt datetime2(3) NOT NULL DEFAULT (SYSUTCDATETIME()),
        CONSTRAINT UQ_PostRevision_Number UNIQUE (PostID, RevisionNo),
        CONSTRAINT CK_PostRevision_Number CHECK (RevisionNo > 0),
        CONSTRAINT CK_PostRevision_Body CHECK (LEN(Body) > 0)
    );

    CREATE TABLE social.Comment
    (
        CommentID bigint IDENTITY(1,1) NOT NULL PRIMARY KEY,
        PostID bigint NOT NULL REFERENCES social.Post(PostID),
        AuthorProfileID bigint NOT NULL REFERENCES auth.UserProfile(ProfileID),
        [Status] varchar(12) NOT NULL DEFAULT ('DRAFT'),
        CreatedAt datetime2(3) NOT NULL DEFAULT (SYSUTCDATETIME()),
        PublishedAt datetime2(3) NULL,
        CONSTRAINT CK_Comment_Status CHECK ([Status] IN ('DRAFT','PUBLISHED','HIDDEN','DELETED')),
        CONSTRAINT CK_Comment_Publication CHECK
            (([Status] <> 'PUBLISHED' OR PublishedAt IS NOT NULL)
             AND (PublishedAt IS NULL OR PublishedAt >= CreatedAt))
    );

    CREATE TABLE social.CommentRevision
    (
        RevisionID bigint IDENTITY(1,1) NOT NULL PRIMARY KEY,
        CommentID bigint NOT NULL REFERENCES social.Comment(CommentID),
        RevisionNo int NOT NULL,
        Body nvarchar(max) NOT NULL,
        ChangedAt datetime2(3) NOT NULL DEFAULT (SYSUTCDATETIME()),
        CONSTRAINT UQ_CommentRevision_Number UNIQUE (CommentID, RevisionNo),
        CONSTRAINT CK_CommentRevision_Number CHECK (RevisionNo > 0),
        CONSTRAINT CK_CommentRevision_Body CHECK (LEN(Body) > 0)
    );

    CREATE TABLE social.Document
    (
        DocumentID bigint IDENTITY(1,1) NOT NULL PRIMARY KEY,
        PostID bigint NOT NULL REFERENCES social.Post(PostID),
        Title nvarchar(250) NOT NULL,
        [Description] nvarchar(2000) NULL,
        CONSTRAINT CK_Document_Title CHECK (LEN(Title) > 0)
    );

    CREATE TABLE social.DocumentVersion
    (
        VersionID bigint IDENTITY(1,1) NOT NULL PRIMARY KEY,
        DocumentID bigint NOT NULL REFERENCES social.Document(DocumentID),
        VersionNo int NOT NULL,
        FileName nvarchar(260) NULL,
        StorageObjectKey varchar(80) COLLATE Latin1_General_100_BIN2 NULL,
        PlainText nvarchar(max) NULL,
        CreatedAt datetime2(3) NOT NULL DEFAULT (SYSUTCDATETIME()),
        CONSTRAINT UQ_DocumentVersion_Number UNIQUE (DocumentID, VersionNo),
        CONSTRAINT CK_DocumentVersion_Number CHECK (VersionNo > 0),
        CONSTRAINT CK_DocumentVersion_Payload CHECK
            ((FileName IS NULL AND StorageObjectKey IS NULL AND PlainText IS NOT NULL
              AND LEN(PlainText) > 0 AND DATALENGTH(PlainText) <= 10485760)
             OR (FileName IS NOT NULL AND LEN(FileName) > 0
                 AND StorageObjectKey IS NOT NULL AND PlainText IS NULL
                 AND DATALENGTH(StorageObjectKey) = 42
                 AND LEFT(StorageObjectKey,10) = 'documents/'
                 AND SUBSTRING(StorageObjectKey,11,32) NOT LIKE '%[^0-9a-f]%'))
    );

    CREATE TABLE social.PostReaction
    (
        ProfileID bigint NOT NULL REFERENCES auth.UserProfile(ProfileID),
        PostID bigint NOT NULL REFERENCES social.Post(PostID),
        ReactionType varchar(12) NOT NULL,
        CreatedAt datetime2(3) NOT NULL DEFAULT (SYSUTCDATETIME()),
        CONSTRAINT PK_PostReaction PRIMARY KEY (ProfileID, PostID),
        CONSTRAINT CK_PostReaction_Type CHECK (ReactionType IN ('LIKE','HELPFUL','INSIGHTFUL'))
    );

    CREATE TABLE social.CommentReaction
    (
        ProfileID bigint NOT NULL REFERENCES auth.UserProfile(ProfileID),
        CommentID bigint NOT NULL REFERENCES social.Comment(CommentID),
        ReactionType varchar(12) NOT NULL,
        CreatedAt datetime2(3) NOT NULL DEFAULT (SYSUTCDATETIME()),
        CONSTRAINT PK_CommentReaction PRIMARY KEY (ProfileID, CommentID),
        CONSTRAINT CK_CommentReaction_Type CHECK (ReactionType IN ('LIKE','HELPFUL','INSIGHTFUL'))
    );

    CREATE INDEX IX_UserProfile_UserID ON auth.UserProfile (UserID);
    CREATE INDEX IX_Post_Community_Status
        ON social.Post (CommunityID, [Status], PublishedAt DESC, PostID DESC);
    CREATE INDEX IX_Comment_PostID ON social.Comment (PostID);
    CREATE INDEX IX_Document_PostID ON social.Document (PostID);

    WHILE @@TRANCOUNT > 0
        COMMIT TRANSACTION;
END TRY
BEGIN CATCH
    IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
    THROW;
END CATCH;
GO

-- 01-access.sql
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO

CREATE OR ALTER FUNCTION auth.fn_CanReadCommunity
(
    @ProfileID bigint,
    @CommunityID bigint
)
RETURNS TABLE
AS
RETURN
(
    SELECT p.ProfileID, c.CommunityID
    FROM auth.UserProfile AS p
    JOIN auth.UserAccount AS a ON a.UserID = p.UserID
    CROSS JOIN social.Community AS c
    WHERE p.ProfileID = @ProfileID
      AND c.CommunityID = @CommunityID
      AND a.AccountStatus = 'ACTIVE'
      -- A restricted database user may use only profiles of their own account.
      AND (ISNULL(IS_MEMBER(N'coursework_user'), 0) = 0 OR a.Login = USER_NAME())
      AND NOT EXISTS
      (
          SELECT 1
          FROM social.MemberOf AS m
          WHERE m.ProfileID = p.ProfileID
            AND m.CommunityID = c.CommunityID
            AND m.EndedAt IS NULL
            AND m.MemberStatus IN ('BLOCKED', 'BANNED')
      )
      AND
      (
          c.Visibility = 'PUBLIC'
          OR c.OwnerProfileID = p.ProfileID
          OR EXISTS
          (
              SELECT 1
              FROM social.MemberOf AS m
              WHERE m.ProfileID = p.ProfileID
                AND m.CommunityID = c.CommunityID
                AND m.EndedAt IS NULL
                AND m.MemberStatus = 'ACTIVE'
          )
      )
);
GO

CREATE OR ALTER FUNCTION auth.fn_CanPublishInCommunity
(
    @ProfileID bigint,
    @CommunityID bigint
)
RETURNS TABLE
AS
RETURN
(
    SELECT access.ProfileID, access.CommunityID
    FROM auth.fn_CanReadCommunity(@ProfileID, @CommunityID) AS access
    JOIN social.Community AS c ON c.CommunityID = access.CommunityID
    WHERE c.OwnerProfileID = access.ProfileID
       OR EXISTS
       (
           SELECT 1
           FROM social.MemberOf AS m
           WHERE m.ProfileID = access.ProfileID
             AND m.CommunityID = access.CommunityID
             AND m.EndedAt IS NULL
             AND m.MemberStatus = 'ACTIVE'
       )
);
GO

CREATE OR ALTER FUNCTION auth.fn_CanReadPost
(
    @ProfileID bigint,
    @PostID bigint
)
RETURNS TABLE
AS
RETURN
(
    SELECT access.ProfileID, p.PostID, p.CommunityID
    FROM social.Post AS p
    CROSS APPLY auth.fn_CanReadCommunity(@ProfileID, p.CommunityID) AS access
    WHERE p.PostID = @PostID
      AND p.Status = 'PUBLISHED'
);
GO

CREATE OR ALTER VIEW social.vw_LatestPostRevision
AS
    SELECT r.PostID, r.RevisionID, r.RevisionNo, r.Body, r.ChangedAt
    FROM social.PostRevision AS r
    JOIN
    (
        SELECT PostID, MAX(RevisionNo) AS RevisionNo
        FROM social.PostRevision
        GROUP BY PostID
    ) AS latest
      ON latest.PostID = r.PostID
     AND latest.RevisionNo = r.RevisionNo;
GO

CREATE OR ALTER PROCEDURE social.usp_ListFeed
    @ProfileID bigint,
    @Limit int = 50
AS
BEGIN
    SET NOCOUNT ON;

    IF @Limit IS NULL OR @Limit NOT BETWEEN 1 AND 100
        THROW 52001, N'Feed limit must be between 1 and 100.', 1;

    SELECT TOP (@Limit)
        p.PostID, p.CommunityID, p.AuthorProfileID, p.PublishedAt,
        latest.RevisionNo, latest.Body
    FROM social.Post AS p
    CROSS APPLY auth.fn_CanReadPost(@ProfileID, p.PostID) AS access
    JOIN social.Community AS c ON c.CommunityID = access.CommunityID
    LEFT JOIN social.[Follow] AS f
      ON f.FollowerProfileID = access.ProfileID
     AND f.FollowedProfileID = p.AuthorProfileID
    LEFT JOIN social.MemberOf AS m
      ON m.ProfileID = access.ProfileID
     AND m.CommunityID = access.CommunityID
     AND m.EndedAt IS NULL
     AND m.MemberStatus = 'ACTIVE'
    JOIN social.vw_LatestPostRevision AS latest ON latest.PostID = p.PostID
    ORDER BY
        CASE WHEN f.FollowedProfileID IS NOT NULL THEN 1 ELSE 0 END DESC,
        CASE WHEN c.OwnerProfileID = access.ProfileID OR m.MembershipID IS NOT NULL THEN 1 ELSE 0 END DESC,
        p.PublishedAt DESC,
        p.PostID DESC;
END;
GO

CREATE OR ALTER PROCEDURE social.usp_GetDocumentVersion
    @ProfileID bigint,
    @DocumentID bigint,
    @VersionNo int = NULL
AS
BEGIN
    SET NOCOUNT ON;

    SELECT
        d.DocumentID, d.PostID, d.Title, d.Description,
        selected.VersionID, selected.VersionNo, selected.FileName,
        selected.StorageObjectKey, selected.PlainText, selected.CreatedAt
    FROM social.Document AS d
    CROSS APPLY auth.fn_CanReadPost(@ProfileID, d.PostID) AS access
    CROSS APPLY
    (
        SELECT TOP (1)
            v.VersionID, v.VersionNo, v.FileName, v.StorageObjectKey, v.PlainText, v.CreatedAt
        FROM social.DocumentVersion AS v
        WHERE v.DocumentID = d.DocumentID
          AND (@VersionNo IS NULL OR v.VersionNo = @VersionNo)
        ORDER BY v.VersionNo DESC
    ) AS selected
    WHERE d.DocumentID = @DocumentID;
END;
GO

-- 02-content-procedures.sql
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO

CREATE OR ALTER PROCEDURE social.usp_PublishPost
    @AuthorProfileID bigint,
    @CommunityID bigint,
    @Body nvarchar(max),
    @PostID bigint = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT OFF;

    DECLARE @OwnTransaction bit = CASE WHEN @@TRANCOUNT = 0 THEN 1 ELSE 0 END;
    DECLARE @TargetPostID bigint = @PostID;

    BEGIN TRY
        IF @OwnTransaction = 1
            BEGIN TRANSACTION;

        IF @TargetPostID IS NULL
        BEGIN
            DECLARE @Now datetime2(3) = SYSUTCDATETIME();
            INSERT INTO social.Post (AuthorProfileID, CommunityID, Status, CreatedAt, PublishedAt)
            SELECT @AuthorProfileID, @CommunityID, 'PUBLISHED', @Now, @Now
            WHERE EXISTS (
                SELECT 1
                FROM auth.fn_CanPublishInCommunity(@AuthorProfileID, @CommunityID)
            );

            IF @@ROWCOUNT = 0
                THROW 51001, N'Post or community is unavailable to this profile.', 1;

            SET @TargetPostID = CONVERT(bigint, SCOPE_IDENTITY());
        END
        ELSE
        BEGIN
            -- Lock the parent until the next revision number is saved.
            UPDATE social.Post
            SET Status = Status
            WHERE PostID = @TargetPostID
              AND AuthorProfileID = @AuthorProfileID
              AND CommunityID = @CommunityID
              AND Status = 'PUBLISHED'
              AND EXISTS (
                  SELECT 1
                  FROM auth.fn_CanPublishInCommunity(@AuthorProfileID, @CommunityID)
              );

            IF @@ROWCOUNT = 0
                THROW 51001, N'Post or community is unavailable to this profile.', 1;
        END;

        INSERT INTO social.PostRevision (PostID, RevisionNo, Body)
        SELECT @TargetPostID, COALESCE(MAX(RevisionNo), 0) + 1, @Body
        FROM social.PostRevision
        WHERE PostID = @TargetPostID;

        -- With implicit transactions enabled, BEGIN TRANSACTION can add two levels.
        IF @OwnTransaction = 1
            WHILE @@TRANCOUNT > 0
                COMMIT TRANSACTION;

        SET @PostID = @TargetPostID;
    END TRY
    BEGIN CATCH
        IF @OwnTransaction = 1 AND XACT_STATE() <> 0
            ROLLBACK TRANSACTION;
        ELSE IF XACT_STATE() = 1 AND @PostID IS NULL AND @TargetPostID IS NOT NULL
            DELETE FROM social.Post WHERE PostID = @TargetPostID;

        THROW;
    END CATCH;
END;
GO

CREATE OR ALTER PROCEDURE social.usp_PublishComment
    @AuthorProfileID bigint,
    @PostID bigint,
    @Body nvarchar(max),
    @CommentID bigint = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT OFF;

    DECLARE @OwnTransaction bit = CASE WHEN @@TRANCOUNT = 0 THEN 1 ELSE 0 END;
    DECLARE @TargetCommentID bigint = @CommentID;

    BEGIN TRY
        IF @OwnTransaction = 1
            BEGIN TRANSACTION;

        -- Keep the post published while adding a comment or its revision.
        UPDATE p
        SET Status = p.Status
        FROM social.Post AS p
        WHERE p.PostID = @PostID
          AND p.Status = 'PUBLISHED'
          AND EXISTS (
              SELECT 1
              FROM auth.fn_CanPublishInCommunity(@AuthorProfileID, p.CommunityID)
          );

        IF @@ROWCOUNT = 0
            THROW 51002, N'Comment or post is unavailable to this profile.', 1;

        IF @TargetCommentID IS NULL
        BEGIN
            DECLARE @Now datetime2(3) = SYSUTCDATETIME();
            INSERT INTO social.Comment (AuthorProfileID, PostID, Status, CreatedAt, PublishedAt)
            VALUES (@AuthorProfileID, @PostID, 'PUBLISHED', @Now, @Now);

            SET @TargetCommentID = CONVERT(bigint, SCOPE_IDENTITY());
        END
        ELSE
        BEGIN
            UPDATE social.Comment
            SET Status = Status
            WHERE CommentID = @TargetCommentID
              AND PostID = @PostID
              AND AuthorProfileID = @AuthorProfileID
              AND Status = 'PUBLISHED';

            IF @@ROWCOUNT = 0
                THROW 51002, N'Comment or post is unavailable to this profile.', 1;
        END;

        INSERT INTO social.CommentRevision (CommentID, RevisionNo, Body)
        SELECT @TargetCommentID, COALESCE(MAX(RevisionNo), 0) + 1, @Body
        FROM social.CommentRevision
        WHERE CommentID = @TargetCommentID;

        IF @OwnTransaction = 1
            WHILE @@TRANCOUNT > 0
                COMMIT TRANSACTION;

        SET @CommentID = @TargetCommentID;
    END TRY
    BEGIN CATCH
        IF @OwnTransaction = 1 AND XACT_STATE() <> 0
            ROLLBACK TRANSACTION;
        ELSE IF XACT_STATE() = 1 AND @CommentID IS NULL AND @TargetCommentID IS NOT NULL
            DELETE FROM social.Comment WHERE CommentID = @TargetCommentID;

        THROW;
    END CATCH;
END;
GO

CREATE OR ALTER PROCEDURE social.usp_SaveDocumentVersion
    @AuthorProfileID bigint,
    @PostID bigint,
    @Title nvarchar(250),
    @Description nvarchar(2000) = NULL,
    @FileName nvarchar(260) = NULL,
    @StorageObjectKey varchar(80) = NULL,
    @PlainText nvarchar(max) = NULL,
    @DocumentID bigint = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT OFF;

    DECLARE @OwnTransaction bit = CASE WHEN @@TRANCOUNT = 0 THEN 1 ELSE 0 END;
    DECLARE @TargetDocumentID bigint = @DocumentID;
    DECLARE @NewVersionID bigint;

    BEGIN TRY
        IF @OwnTransaction = 1
            BEGIN TRANSACTION;

        UPDATE p
        SET Status = p.Status
        FROM social.Post AS p
        WHERE p.PostID = @PostID
          AND p.AuthorProfileID = @AuthorProfileID
          AND p.Status = 'PUBLISHED'
          AND EXISTS (
              SELECT 1
              FROM auth.fn_CanPublishInCommunity(@AuthorProfileID, p.CommunityID)
          );

        IF @@ROWCOUNT = 0
            THROW 51003, N'Document or post is unavailable to this profile.', 1;

        IF @TargetDocumentID IS NULL
        BEGIN
            INSERT INTO social.Document (PostID, Title, Description)
            VALUES (@PostID, @Title, @Description);

            SET @TargetDocumentID = CONVERT(bigint, SCOPE_IDENTITY());
        END
        ELSE
        BEGIN
            UPDATE social.Document
            SET Title = Title
            WHERE DocumentID = @TargetDocumentID AND PostID = @PostID;

            IF @@ROWCOUNT = 0
                THROW 51003, N'Document or post is unavailable to this profile.', 1;
        END;

        INSERT INTO social.DocumentVersion (DocumentID, VersionNo, FileName, StorageObjectKey, PlainText)
        SELECT @TargetDocumentID, COALESCE(MAX(VersionNo), 0) + 1, @FileName, @StorageObjectKey, @PlainText
        FROM social.DocumentVersion
        WHERE DocumentID = @TargetDocumentID;

        SET @NewVersionID = CONVERT(bigint, SCOPE_IDENTITY());

        -- Change existing metadata after the new version has passed validation.
        IF @DocumentID IS NOT NULL
            UPDATE social.Document
            SET Title = @Title, Description = @Description
            WHERE DocumentID = @TargetDocumentID;

        IF @OwnTransaction = 1
            WHILE @@TRANCOUNT > 0
                COMMIT TRANSACTION;

        SET @DocumentID = @TargetDocumentID;
    END TRY
    BEGIN CATCH
        IF @OwnTransaction = 1 AND XACT_STATE() <> 0
            ROLLBACK TRANSACTION;
        ELSE IF XACT_STATE() = 1
        BEGIN
            IF @NewVersionID IS NOT NULL
                DELETE FROM social.DocumentVersion WHERE VersionID = @NewVersionID;

            IF @DocumentID IS NULL AND @TargetDocumentID IS NOT NULL
                DELETE FROM social.Document WHERE DocumentID = @TargetDocumentID;
        END;

        THROW;
    END CATCH;
END;
GO

-- 03-post-trigger.sql
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO

CREATE OR ALTER TRIGGER social.trg_Post_PreservePublication
ON social.Post
AFTER UPDATE
AS
BEGIN
    SET NOCOUNT ON;

    IF EXISTS
    (
        SELECT 1
        FROM inserted AS i
        JOIN deleted AS d ON d.PostID = i.PostID
        WHERE d.PublishedAt IS NOT NULL
          AND
          (
              i.AuthorProfileID <> d.AuthorProfileID
              OR i.CommunityID <> d.CommunityID
              OR i.PublishedAt IS NULL
              OR i.PublishedAt <> d.PublishedAt
          )
    )
        THROW 52002, N'A published post keeps its author, community and publication time.', 1;
END;
GO

CREATE OR ALTER TRIGGER social.trg_Comment_PreservePublication
ON social.Comment
AFTER UPDATE
AS
BEGIN
    SET NOCOUNT ON;

    IF EXISTS
    (
        SELECT 1
        FROM inserted AS i
        JOIN deleted AS d ON d.CommentID = i.CommentID
        WHERE d.PublishedAt IS NOT NULL
          AND
          (
              i.AuthorProfileID <> d.AuthorProfileID
              OR i.PostID <> d.PostID
              OR i.PublishedAt IS NULL
              OR i.PublishedAt <> d.PublishedAt
          )
    )
        THROW 52003, N'A published comment keeps its author, post and publication time.', 1;
END;
GO

CREATE OR ALTER TRIGGER social.trg_Document_PreservePost
ON social.Document
AFTER UPDATE
AS
BEGIN
    SET NOCOUNT ON;

    IF EXISTS
    (
        SELECT 1
        FROM inserted AS i
        JOIN deleted AS d ON d.DocumentID = i.DocumentID
        JOIN social.DocumentVersion AS v ON v.DocumentID = d.DocumentID
        WHERE i.PostID <> d.PostID
    )
        THROW 52004, N'A document with saved versions keeps its original post.', 1;
END;
GO

-- 04-unique-views.sql
-- Uniqueness for the two subsets, using indexed views as in lab 13.
SET ANSI_NULLS ON;
SET ANSI_PADDING ON;
SET ANSI_WARNINGS ON;
SET ARITHABORT ON;
SET CONCAT_NULL_YIELDS_NULL ON;
SET QUOTED_IDENTIFIER ON;
SET NUMERIC_ROUNDABORT OFF;

IF @@TRANCOUNT <> 0
    THROW 51500, N'Run this schema script without an open transaction.', 1;

BEGIN TRY
    BEGIN TRANSACTION;

    IF OBJECT_ID(N'social.vw_CurrentMemberships', N'V') IS NULL
        EXEC(N'CREATE VIEW social.vw_CurrentMemberships
            WITH SCHEMABINDING
            AS
                SELECT ProfileID, CommunityID
                FROM social.MemberOf
                WHERE EndedAt IS NULL;');

    IF NOT EXISTS
    (
        SELECT 1
        FROM sys.indexes
        WHERE object_id = OBJECT_ID(N'social.vw_CurrentMemberships', N'V')
          AND name = N'UX_MemberOf_Current'
    )
        CREATE UNIQUE CLUSTERED INDEX UX_MemberOf_Current
            ON social.vw_CurrentMemberships (ProfileID, CommunityID);

    IF OBJECT_ID(N'social.vw_DocumentStorageKeys', N'V') IS NULL
        EXEC(N'CREATE VIEW social.vw_DocumentStorageKeys
            WITH SCHEMABINDING
            AS
                SELECT StorageObjectKey
                FROM social.DocumentVersion
                WHERE StorageObjectKey IS NOT NULL;');

    IF NOT EXISTS
    (
        SELECT 1
        FROM sys.indexes
        WHERE object_id = OBJECT_ID(N'social.vw_DocumentStorageKeys', N'V')
          AND name = N'UX_DocumentVersion_Object'
    )
        CREATE UNIQUE CLUSTERED INDEX UX_DocumentVersion_Object
            ON social.vw_DocumentStorageKeys (StorageObjectKey);

    -- Remove the old indexes only after the new ones enforce the same rules.
    IF EXISTS
    (
        SELECT 1
        FROM sys.indexes
        WHERE object_id = OBJECT_ID(N'social.MemberOf', N'U')
          AND name = N'UX_MemberOf_Current'
          AND has_filter = 1
    )
        DROP INDEX UX_MemberOf_Current ON social.MemberOf;

    IF EXISTS
    (
        SELECT 1
        FROM sys.indexes
        WHERE object_id = OBJECT_ID(N'social.DocumentVersion', N'U')
          AND name = N'UX_DocumentVersion_Object'
          AND has_filter = 1
    )
        DROP INDEX UX_DocumentVersion_Object ON social.DocumentVersion;

    WHILE @@TRANCOUNT > 0
        COMMIT TRANSACTION;
END TRY
BEGIN CATCH
    IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
    THROW;
END CATCH;
GO

-- 05-defense-objects.sql
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO

CREATE OR ALTER FUNCTION auth.fn_HasReadAccess
(
    @ProfileID bigint,
    @PostID bigint
)
RETURNS bit
AS
BEGIN
    IF EXISTS (SELECT 1 FROM auth.fn_CanReadPost(@ProfileID, @PostID))
        RETURN 1;

    RETURN 0;
END;
GO

CREATE OR ALTER VIEW auth.vw_ProfileEditor
AS
    SELECT ProfileID, UserID, DisplayName, Bio, ProfileVisibility, LogoID
    FROM auth.UserProfile;
GO

CREATE OR ALTER PROCEDURE social.usp_ListCommunityStats
    @ProfileID bigint
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @CommunityID bigint, @CommunityName nvarchar(160);
    DECLARE @Stats TABLE
    (
        CommunityID bigint,
        CommunityName nvarchar(160),
        PublishedPostCount int
    );

    -- The cursor iterates only communities accessible to the selected profile.
    DECLARE CommunityCursor CURSOR LOCAL FAST_FORWARD FOR
        SELECT c.CommunityID, c.CommunityName
        FROM social.Community AS c
        CROSS APPLY auth.fn_CanReadCommunity(@ProfileID, c.CommunityID) AS access
        ORDER BY c.CommunityID;

    OPEN CommunityCursor;
    FETCH NEXT FROM CommunityCursor INTO @CommunityID, @CommunityName;

    WHILE @@FETCH_STATUS = 0
    BEGIN
        -- Recheck access while counting, and include communities with no posts.
        INSERT INTO @Stats (CommunityID, CommunityName, PublishedPostCount)
        SELECT access.CommunityID, @CommunityName, COUNT(p.PostID)
        FROM auth.fn_CanReadCommunity(@ProfileID, @CommunityID) AS access
        LEFT JOIN social.Post AS p ON p.CommunityID = access.CommunityID AND p.Status = 'PUBLISHED'
        GROUP BY access.CommunityID;

        FETCH NEXT FROM CommunityCursor INTO @CommunityID, @CommunityName;
    END;

    CLOSE CommunityCursor;
    DEALLOCATE CommunityCursor;

    SELECT CommunityID, CommunityName, PublishedPostCount
    FROM @Stats
    ORDER BY CommunityID;
END;
GO

-- 06-security.sql
-- End users work through procedures and functions.
IF DATABASE_PRINCIPAL_ID(N'coursework_user') IS NULL
    CREATE ROLE coursework_user AUTHORIZATION dbo;
GO

GRANT SELECT ON OBJECT::auth.fn_CanReadCommunity TO coursework_user;
GRANT SELECT ON OBJECT::auth.fn_CanPublishInCommunity TO coursework_user;
GRANT SELECT ON OBJECT::auth.fn_CanReadPost TO coursework_user;
GRANT EXECUTE ON OBJECT::auth.fn_HasReadAccess TO coursework_user;

GRANT EXECUTE ON OBJECT::social.usp_ListFeed TO coursework_user;
GRANT EXECUTE ON OBJECT::social.usp_GetDocumentVersion TO coursework_user;
GRANT EXECUTE ON OBJECT::social.usp_PublishPost TO coursework_user;
GRANT EXECUTE ON OBJECT::social.usp_PublishComment TO coursework_user;
GRANT EXECUTE ON OBJECT::social.usp_SaveDocumentVersion TO coursework_user;
GRANT EXECUTE ON OBJECT::social.usp_ListCommunityStats TO coursework_user;
GO

-- END COURSEWORK SCHEMA

-- Демонстрационные данные
SET NOCOUNT ON;
SET XACT_ABORT OFF;

DECLARE @IvanAccount bigint, @AnnaAccount bigint, @MaximAccount bigint,
        @Ivan bigint, @Anna bigint, @AnnaPersonal bigint, @Maxim bigint,
        @PublicCommunity bigint, @PrivateCommunity bigint,
        @PublicPost bigint, @PrivatePost bigint, @AnnaPost bigint,
        @PublicComment bigint, @PrivateComment bigint,
        @PublicDocument bigint, @PrivateDocument bigint;

BEGIN TRY
    BEGIN TRANSACTION;

    -- Аккаунты и профили. Анна пользуется двумя профилями одного аккаунта.
    -- PasswordHash содержит условные значения для демонстрации таблицы.
    INSERT INTO auth.UserAccount (Login, EmailNormalized, PasswordHash)
    VALUES (N'ivan', N'ivan@example.invalid', 'demo-hash-ivan');
    SET @IvanAccount = SCOPE_IDENTITY();

    INSERT INTO auth.UserAccount (Login, EmailNormalized, PasswordHash)
    VALUES (N'anna', N'anna@example.invalid', 'demo-hash-anna');
    SET @AnnaAccount = SCOPE_IDENTITY();

    INSERT INTO auth.UserAccount (Login, EmailNormalized, PasswordHash)
    VALUES (N'maxim', N'maxim@example.invalid', 'demo-hash-maxim');
    SET @MaximAccount = SCOPE_IDENTITY();

    INSERT INTO auth.UserProfile (UserID, DisplayName, Bio, LogoID)
    VALUES (@IvanAccount, N'Иван', N'Изучаю базы данных', '00000000000000000000000000000001');
    SET @Ivan = SCOPE_IDENTITY();

    INSERT INTO auth.UserProfile (UserID, DisplayName, Bio, LogoID)
    VALUES (@AnnaAccount, N'Анна', N'Студентка, учебный профиль', '00000000000000000000000000000002');
    SET @Anna = SCOPE_IDENTITY();

    INSERT INTO auth.UserProfile (UserID, DisplayName, ProfileVisibility)
    VALUES (@AnnaAccount, N'Анна (личный профиль)', 'PRIVATE');
    SET @AnnaPersonal = SCOPE_IDENTITY();

    INSERT INTO auth.UserProfile (UserID, DisplayName, Bio)
    VALUES (@MaximAccount, N'Максим', N'Интересуюсь программированием');
    SET @Maxim = SCOPE_IDENTITY();

    -- Открытое и закрытое сообщества. В закрытой группе хранится история вступлений.
    INSERT INTO social.Community (OwnerProfileID, CommunityName, Visibility)
    VALUES (@Ivan, N'Технологии и SQL', 'PUBLIC');
    SET @PublicCommunity = SCOPE_IDENTITY();

    INSERT INTO social.Community (OwnerProfileID, CommunityName, Visibility)
    VALUES (@Ivan, N'Подготовка к защите КДЗ', 'PRIVATE');
    SET @PrivateCommunity = SCOPE_IDENTITY();

    INSERT INTO social.MemberOf (ProfileID, CommunityID, MemberStatus, JoinedAt, EndedAt)
    VALUES (@Anna, @PrivateCommunity, 'LEFT', '20260110', '20260115');

    INSERT INTO social.MemberOf (ProfileID, CommunityID, MemberStatus)
    VALUES (@Anna, @PublicCommunity, 'ACTIVE'),
           (@Anna, @PrivateCommunity, 'ACTIVE'),
           (@AnnaPersonal, @PrivateCommunity, 'PENDING');

    -- Подписки и три публикации. Иван редактирует закрытый пост.
    INSERT INTO social.Follow (FollowerProfileID, FollowedProfileID)
    VALUES (@Anna, @Ivan), (@AnnaPersonal, @Ivan), (@Maxim, @Ivan), (@Ivan, @Anna);

    EXEC social.usp_PublishPost @Ivan, @PublicCommunity,
        N'Как первичные и внешние ключи помогают проектировать таблицы?', @PublicPost OUTPUT;
    EXEC social.usp_PublishPost @Anna, @PublicCommunity,
        N'Поделитесь примерами запросов с JOIN.', @AnnaPost OUTPUT;
    EXEC social.usp_PublishPost @Ivan, @PrivateCommunity,
        N'Выложил материалы для нашей защиты.', @PrivatePost OUTPUT;
    EXEC social.usp_PublishPost @Ivan, @PrivateCommunity,
        N'Выложил материалы для нашей защиты и добавил пример с транзакциями.', @PrivatePost OUTPUT;

    -- Комментарии и история правок.
    EXEC social.usp_PublishComment @Anna, @PublicPost,
        N'Составные ключи особенно удобны в таблицах связей.', @PublicComment OUTPUT;
    EXEC social.usp_PublishComment @Anna, @PrivatePost,
        N'Спасибо, изучу материалы.', @PrivateComment OUTPUT;
    EXEC social.usp_PublishComment @Anna, @PrivatePost,
        N'Спасибо, изучу ещё примеры ROLLBACK и COMMIT.', @PrivateComment OUTPUT;

    -- Вложения: текстовые заметки и PDF из коллекции documents в Firestore.
    EXEC social.usp_SaveDocumentVersion
        @AuthorProfileID = @Anna, @PostID = @AnnaPost,
        @Title = N'Пример JOIN', @PlainText = N'SELECT * FROM social.Post p JOIN auth.UserProfile u ON p.AuthorProfileID = u.ProfileID;',
        @DocumentID = @PublicDocument OUTPUT;
    EXEC social.usp_SaveDocumentVersion
        @AuthorProfileID = @Anna, @PostID = @AnnaPost,
        @Title = N'Пример JOIN', @FileName = N'database-model.pdf',
        @StorageObjectKey = 'documents/00000000000000000000000000000002',
        @DocumentID = @PublicDocument OUTPUT;
    EXEC social.usp_SaveDocumentVersion
        @AuthorProfileID = @Anna, @PostID = @AnnaPost,
        @Title = N'Пример JOIN', @FileName = N'sql-notes.pdf',
        @StorageObjectKey = 'documents/00000000000000000000000000000003',
        @DocumentID = @PublicDocument OUTPUT;
    EXEC social.usp_SaveDocumentVersion
        @AuthorProfileID = @Ivan, @PostID = @PrivatePost,
        @Title = N'Материалы к защите', @PlainText = N'Разобрать схему, транзакции и индексы.',
        @DocumentID = @PrivateDocument OUTPUT;
    EXEC social.usp_SaveDocumentVersion
        @AuthorProfileID = @Ivan, @PostID = @PrivatePost,
        @Title = N'Материалы к защите', @FileName = N'firestore-demo.pdf',
        @StorageObjectKey = 'documents/00000000000000000000000000000001',
        @DocumentID = @PrivateDocument OUTPUT;

    -- Реакции профилей на посты и на комментарии.
    INSERT INTO social.PostReaction (ProfileID, PostID, ReactionType)
    VALUES (@Anna, @PublicPost, 'HELPFUL'), (@Maxim, @PublicPost, 'LIKE'),
           (@Ivan, @AnnaPost, 'INSIGHTFUL'), (@Anna, @PrivatePost, 'LIKE');

    INSERT INTO social.CommentReaction (ProfileID, CommentID, ReactionType)
    VALUES (@Ivan, @PublicComment, 'LIKE'), (@Ivan, @PrivateComment, 'HELPFUL');

    WHILE @@TRANCOUNT > 0
        COMMIT TRANSACTION;
END TRY
BEGIN CATCH
    IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
    THROW;
END CATCH;
GO

-- Примеры запросов для защиты. Данные уже сохранены в БД.
-- В этой базе Иван — профиль 1, Анна — 2, личный профиль Анны — 3,
-- Максим — 4. Закрытое сообщество — 2, закрытый пост — 3, его документ — 2.
-- 1. Связь 1:N между аккаунтом и профилями.
SELECT a.Login, p.ProfileID, p.DisplayName, p.ProfileVisibility, p.LogoID
FROM auth.UserAccount a
JOIN auth.UserProfile p ON p.UserID = a.UserID
ORDER BY p.ProfileID;

-- 2. Незавершённое членство и история выхода из сообщества.
SELECT p.DisplayName, c.CommunityName, m.MemberStatus, m.JoinedAt, m.EndedAt
FROM social.MemberOf m
JOIN auth.UserProfile p ON p.ProfileID = m.ProfileID
JOIN social.Community c ON c.CommunityID = m.CommunityID
ORDER BY m.CommunityID, m.ProfileID, m.JoinedAt;

-- 3. История редакций закрытого поста и его комментария.
SELECT RevisionNo, Body FROM social.PostRevision WHERE PostID = 3 ORDER BY RevisionNo;
SELECT RevisionNo, Body FROM social.CommentRevision WHERE CommentID = 2 ORDER BY RevisionNo;

-- 4. Представление возвращает только последнюю редакцию каждого поста.
SELECT PostID, RevisionNo, Body FROM social.vw_LatestPostRevision ORDER BY PostID;

-- 5. Анна читает закрытый пост через учебный профиль. Личный профиль не получает доступ.
SELECT p.DisplayName, CASE WHEN access.PostID IS NULL THEN 0 ELSE 1 END AS CanReadPrivatePost
FROM auth.UserProfile p
OUTER APPLY auth.fn_CanReadPost(p.ProfileID, 3) AS access
ORDER BY p.ProfileID;

EXEC social.usp_ListFeed 2;
EXEC social.usp_ListFeed 3;

-- 6. Обе версии доступны Анне, а у её личного профиля нет доступа к вложению.
EXEC social.usp_GetDocumentVersion 2, 2, 1;
EXEC social.usp_GetDocumentVersion 2, 2;
EXEC social.usp_GetDocumentVersion 3, 2;
SELECT DocumentID, VersionNo, FileName, StorageObjectKey
FROM social.DocumentVersion
WHERE StorageObjectKey IS NOT NULL
ORDER BY DocumentID, VersionNo;

-- 7. Подписки и реакции.
SELECT * FROM social.Follow ORDER BY FollowerProfileID, FollowedProfileID;
SELECT * FROM social.PostReaction ORDER BY ProfileID, PostID;
SELECT * FROM social.CommentReaction ORDER BY ProfileID, CommentID;

-- 8. Транзакция. Пустая редакция отклоняется, созданный пост откатывается.
DECLARE @PostsBefore int = (SELECT COUNT(*) FROM social.Post);
BEGIN TRY
    EXEC social.usp_PublishPost 1, 1, N' ';
    THROW 51602, N'Проверка пустого текста не сработала.', 1;
END TRY
BEGIN CATCH
    IF ERROR_NUMBER() <> 547 THROW;
    SELECT @PostsBefore AS PostsBefore, COUNT(*) AS PostsAfterRollback FROM social.Post;
END CATCH;

-- 9. Уникальный индекс. У Анны уже есть незавершённое членство в сообществе 2.
SELECT ProfileID, CommunityID FROM social.vw_CurrentMemberships;
BEGIN TRY
    INSERT INTO social.MemberOf (ProfileID, CommunityID, MemberStatus)
    VALUES (2, 2, 'ACTIVE');
    THROW 51603, N'Проверка уникальности членства не сработала.', 1;
END TRY
BEGIN CATCH
    IF ERROR_NUMBER() NOT IN (2601, 2627) THROW;
    SELECT N'Повторное членство отклонено' AS Result, ERROR_NUMBER() AS ErrorNumber;
END CATCH;

-- 10. Триггер. Попытка перенести опубликованный пост в другое сообщество.
BEGIN TRY
    UPDATE social.Post SET CommunityID = 1 WHERE PostID = 3;
    THROW 51604, N'Триггер не сработал.', 1;
END TRY
BEGIN CATCH
    IF ERROR_NUMBER() <> 52002 THROW;
    SELECT N'Изменение сообщества отклонено' AS Result, ERROR_NUMBER() AS ErrorNumber;
END CATCH;
GO

-- Изменяемое представление. Все три операции выполняются над UserProfile.
BEGIN TRANSACTION;
INSERT INTO auth.vw_ProfileEditor (UserID, DisplayName)
VALUES (2, N'Временный профиль');
UPDATE auth.vw_ProfileEditor SET DisplayName = N'Изменённый профиль'
WHERE UserID = 2 AND DisplayName = N'Временный профиль';
SELECT ProfileID, UserID, DisplayName FROM auth.vw_ProfileEditor
WHERE UserID = 2 AND DisplayName = N'Изменённый профиль';
DELETE FROM auth.vw_ProfileEditor
WHERE UserID = 2 AND DisplayName = N'Изменённый профиль';
ROLLBACK TRANSACTION;
GO

-- Триггеры защищают опубликованный комментарий и документ с версиями.
BEGIN TRY
    UPDATE social.Comment SET AuthorProfileID = 1 WHERE CommentID = 2;
    THROW 51608, N'Триггер комментария не сработал.', 1;
END TRY
BEGIN CATCH
    IF ERROR_NUMBER() <> 52003 THROW;
    SELECT N'Изменение автора комментария отклонено' AS Result, ERROR_NUMBER() AS ErrorNumber;
END CATCH;

BEGIN TRY
    UPDATE social.Document SET PostID = 1 WHERE DocumentID = 1;
    THROW 51609, N'Триггер документа не сработал.', 1;
END TRY
BEGIN CATCH
    IF ERROR_NUMBER() <> 52004 THROW;
    SELECT N'Перенос документа отклонён' AS Result, ERROR_NUMBER() AS ErrorNumber;
END CATCH;
GO

-- Курсорная процедура перебирает сообщества, доступные выбранному профилю.
EXEC social.usp_ListCommunityStats 2;
GO

-- Ограниченный пользователь БД. Имя пользователя совпадает с Login аккаунта.
CREATE USER anna WITHOUT LOGIN;
CREATE USER maxim WITHOUT LOGIN;
ALTER ROLE coursework_user ADD MEMBER anna;
ALTER ROLE coursework_user ADD MEMBER maxim;
GO

-- Пользователь Анна видит закрытый пост только от своего учебного профиля.
BEGIN TRY
    EXECUTE AS USER = 'anna';
    SELECT USER_NAME() AS DatabaseUser,
           auth.fn_HasReadAccess(2, 3) AS OwnProfileAccess,
           auth.fn_HasReadAccess(3, 3) AS PersonalProfileAccess,
           auth.fn_HasReadAccess(1, 3) AS OtherAccountAccess,
           ISNULL(HAS_PERMS_BY_NAME('social.Post', 'OBJECT', 'SELECT'), 0) AS DirectTableAccess;
    EXEC social.usp_ListFeed 2;
    EXEC social.usp_GetDocumentVersion 2, 2;
    REVERT;
END TRY
BEGIN CATCH
    IF USER_NAME() = N'anna' REVERT;
    THROW;
END CATCH;
GO

-- Максим не состоит в закрытом сообществе и видит только доступную ленту.
BEGIN TRY
    EXECUTE AS USER = 'maxim';
    SELECT USER_NAME() AS DatabaseUser, auth.fn_HasReadAccess(4, 3) AS PrivatePostAccess;
    EXEC social.usp_ListFeed 4;
    REVERT;
END TRY
BEGIN CATCH
    IF USER_NAME() = N'maxim' REVERT;
    THROW;
END CATCH;
GO

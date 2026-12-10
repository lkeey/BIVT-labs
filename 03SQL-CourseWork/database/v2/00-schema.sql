-- SQL Server 2025. Apply to a new, empty database.
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
SET ANSI_PADDING ON;
SET ANSI_WARNINGS ON;
SET ARITHABORT ON;
SET CONCAT_NULL_YIELDS_NULL ON;
SET NUMERIC_ROUNDABORT OFF;
SET XACT_ABORT ON;
SET IMPLICIT_TRANSACTIONS OFF;

IF DB_ID() <= 4 OR EXISTS (SELECT 1 FROM sys.tables WHERE is_ms_shipped = 0)
    OR SCHEMA_ID(N'auth') IS NOT NULL OR SCHEMA_ID(N'social') IS NOT NULL
    THROW 51500, N'Install the 13-table schema in a new empty user database.', 1;

BEGIN TRY
    BEGIN TRANSACTION;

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
        CONSTRAINT CK_PostRevision_Body CHECK (LEN(TRIM(Body)) > 0)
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
        CONSTRAINT CK_CommentRevision_Body CHECK (LEN(TRIM(Body)) > 0)
    );

    CREATE TABLE social.Document
    (
        DocumentID bigint IDENTITY(1,1) NOT NULL PRIMARY KEY,
        PostID bigint NOT NULL REFERENCES social.Post(PostID),
        Title nvarchar(250) NOT NULL,
        [Description] nvarchar(2000) NULL,
        CONSTRAINT CK_Document_Title CHECK (LEN(TRIM(Title)) > 0)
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
              AND LEN(TRIM(PlainText)) > 0 AND DATALENGTH(PlainText) <= 10485760)
             OR (FileName IS NOT NULL AND LEN(TRIM(FileName)) > 0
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
    CREATE UNIQUE INDEX UX_MemberOf_Current
        ON social.MemberOf (ProfileID, CommunityID) INCLUDE (MemberStatus, [Role]) WHERE EndedAt IS NULL;
    CREATE INDEX IX_Post_Community_Status
        ON social.Post (CommunityID, [Status], PublishedAt DESC, PostID DESC);
    CREATE INDEX IX_Comment_PostID ON social.Comment (PostID);
    CREATE INDEX IX_Document_PostID ON social.Document (PostID);
    CREATE UNIQUE INDEX UX_DocumentVersion_Object
        ON social.DocumentVersion (StorageObjectKey) WHERE StorageObjectKey IS NOT NULL;

    COMMIT TRANSACTION;
END TRY
BEGIN CATCH
    IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
    THROW;
END CATCH;
GO

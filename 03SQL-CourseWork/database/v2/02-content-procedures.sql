CREATE OR ALTER PROCEDURE social.usp_PublishPost
    @AuthorProfileID bigint,
    @CommunityID bigint,
    @Body nvarchar(max),
    @PostID bigint = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT OFF;
    SET IMPLICIT_TRANSACTIONS OFF;
    SET TRANSACTION ISOLATION LEVEL SERIALIZABLE;

    DECLARE @OwnTransaction bit = CASE WHEN @@TRANCOUNT = 0 THEN 1 ELSE 0 END;
    DECLARE @TargetPostID bigint = @PostID;

    IF @OwnTransaction = 1
        BEGIN TRANSACTION;
    ELSE
        SAVE TRANSACTION PublishPost;

    BEGIN TRY
        IF NOT EXISTS (
            SELECT 1
            FROM auth.fn_CanPublishInCommunity(@AuthorProfileID, @CommunityID)
        )
            THROW 51001, N'Post or community is unavailable to this profile.', 1;

        IF @TargetPostID IS NULL
        BEGIN
            DECLARE @Now datetime2(3) = SYSUTCDATETIME();
            INSERT INTO social.Post (AuthorProfileID, CommunityID, Status, CreatedAt, PublishedAt)
            VALUES (@AuthorProfileID, @CommunityID, 'PUBLISHED', @Now, @Now);

            SET @TargetPostID = CONVERT(bigint, SCOPE_IDENTITY());
        END
        ELSE IF NOT EXISTS (
            SELECT 1
            FROM social.Post WITH (UPDLOCK)
            WHERE PostID = @TargetPostID
              AND AuthorProfileID = @AuthorProfileID
              AND CommunityID = @CommunityID
              AND Status = 'PUBLISHED'
        )
            THROW 51001, N'Post or community is unavailable to this profile.', 1;

        -- The parent row serializes revision numbering for this post.
        INSERT INTO social.PostRevision (PostID, RevisionNo, Body)
        SELECT @TargetPostID, COALESCE(MAX(RevisionNo), 0) + 1, @Body
        FROM social.PostRevision
        WHERE PostID = @TargetPostID;

        IF @OwnTransaction = 1
            COMMIT TRANSACTION;

        SET @PostID = @TargetPostID;
    END TRY
    BEGIN CATCH
        IF @OwnTransaction = 1 AND XACT_STATE() <> 0
            ROLLBACK TRANSACTION;
        ELSE IF @OwnTransaction = 0 AND XACT_STATE() = 1
            ROLLBACK TRANSACTION PublishPost;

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
    SET IMPLICIT_TRANSACTIONS OFF;
    SET TRANSACTION ISOLATION LEVEL SERIALIZABLE;

    DECLARE @OwnTransaction bit = CASE WHEN @@TRANCOUNT = 0 THEN 1 ELSE 0 END;
    DECLARE @TargetCommentID bigint = @CommentID;
    DECLARE @CommunityID bigint;

    IF @OwnTransaction = 1
        BEGIN TRANSACTION;
    ELSE
        SAVE TRANSACTION PublishComment;

    BEGIN TRY
        SELECT @CommunityID = CommunityID
        FROM social.Post
        WHERE PostID = @PostID AND Status = 'PUBLISHED';

        IF @CommunityID IS NULL OR NOT EXISTS (
            SELECT 1
            FROM auth.fn_CanPublishInCommunity(@AuthorProfileID, @CommunityID)
        )
            THROW 51002, N'Comment or post is unavailable to this profile.', 1;

        IF @TargetCommentID IS NULL
        BEGIN
            DECLARE @Now datetime2(3) = SYSUTCDATETIME();
            INSERT INTO social.Comment (AuthorProfileID, PostID, Status, CreatedAt, PublishedAt)
            VALUES (@AuthorProfileID, @PostID, 'PUBLISHED', @Now, @Now);

            SET @TargetCommentID = CONVERT(bigint, SCOPE_IDENTITY());
        END
        ELSE IF NOT EXISTS (
            SELECT 1
            FROM social.Comment WITH (UPDLOCK)
            WHERE CommentID = @TargetCommentID
              AND PostID = @PostID
              AND AuthorProfileID = @AuthorProfileID
              AND Status = 'PUBLISHED'
        )
            THROW 51002, N'Comment or post is unavailable to this profile.', 1;

        INSERT INTO social.CommentRevision (CommentID, RevisionNo, Body)
        SELECT @TargetCommentID, COALESCE(MAX(RevisionNo), 0) + 1, @Body
        FROM social.CommentRevision
        WHERE CommentID = @TargetCommentID;

        IF @OwnTransaction = 1
            COMMIT TRANSACTION;

        SET @CommentID = @TargetCommentID;
    END TRY
    BEGIN CATCH
        IF @OwnTransaction = 1 AND XACT_STATE() <> 0
            ROLLBACK TRANSACTION;
        ELSE IF @OwnTransaction = 0 AND XACT_STATE() = 1
            ROLLBACK TRANSACTION PublishComment;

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
    SET IMPLICIT_TRANSACTIONS OFF;
    SET TRANSACTION ISOLATION LEVEL SERIALIZABLE;

    DECLARE @OwnTransaction bit = CASE WHEN @@TRANCOUNT = 0 THEN 1 ELSE 0 END;
    DECLARE @TargetDocumentID bigint = @DocumentID;
    DECLARE @CommunityID bigint;

    IF @OwnTransaction = 1
        BEGIN TRANSACTION;
    ELSE
        SAVE TRANSACTION SaveDocumentVersion;

    BEGIN TRY
        SELECT @CommunityID = CommunityID
        FROM social.Post
        WHERE PostID = @PostID
          AND AuthorProfileID = @AuthorProfileID
          AND Status = 'PUBLISHED';

        IF @CommunityID IS NULL OR NOT EXISTS (
            SELECT 1
            FROM auth.fn_CanPublishInCommunity(@AuthorProfileID, @CommunityID)
        )
            THROW 51003, N'Document or post is unavailable to this profile.', 1;

        IF @TargetDocumentID IS NULL
        BEGIN
            INSERT INTO social.Document (PostID, Title, Description)
            VALUES (@PostID, @Title, @Description);

            SET @TargetDocumentID = CONVERT(bigint, SCOPE_IDENTITY());
        END
        ELSE
        BEGIN
            -- Updating the parent also locks it before assigning the next version number.
            UPDATE social.Document
            SET Title = @Title, Description = @Description
            WHERE DocumentID = @TargetDocumentID AND PostID = @PostID;

            IF @@ROWCOUNT = 0
                THROW 51003, N'Document or post is unavailable to this profile.', 1;
        END;

        INSERT INTO social.DocumentVersion (DocumentID, VersionNo, FileName, StorageObjectKey, PlainText)
        SELECT @TargetDocumentID, COALESCE(MAX(VersionNo), 0) + 1, @FileName, @StorageObjectKey, @PlainText
        FROM social.DocumentVersion
        WHERE DocumentID = @TargetDocumentID;

        IF @OwnTransaction = 1
            COMMIT TRANSACTION;

        SET @DocumentID = @TargetDocumentID;
    END TRY
    BEGIN CATCH
        IF @OwnTransaction = 1 AND XACT_STATE() <> 0
            ROLLBACK TRANSACTION;
        ELSE IF @OwnTransaction = 0 AND XACT_STATE() = 1
            ROLLBACK TRANSACTION SaveDocumentVersion;

        THROW;
    END CATCH;
END;
GO

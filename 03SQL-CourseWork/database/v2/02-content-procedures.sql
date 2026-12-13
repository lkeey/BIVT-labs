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

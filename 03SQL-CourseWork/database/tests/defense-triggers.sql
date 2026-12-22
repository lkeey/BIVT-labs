-- Run in a disposable database after installing the three triggers.
SET NOCOUNT ON;
SET XACT_ABORT OFF;
SET IMPLICIT_TRANSACTIONS OFF;
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
SET ANSI_PADDING ON;
SET ANSI_WARNINGS ON;
SET ARITHABORT ON;
SET CONCAT_NULL_YIELDS_NULL ON;
SET NUMERIC_ROUNDABORT OFF;

IF @@TRANCOUNT <> 0
    THROW 51580, N'Run the trigger tests without an outer transaction.', 1;

DECLARE @Login nvarchar(80) = CONCAT(N'defense-trigger-', NEWID()),
        @UserID bigint, @AuthorID bigint, @OtherAuthorID bigint,
        @CommunityID bigint, @OtherCommunityID bigint,
        @PostID bigint, @OtherPostID bigint,
        @CommentID bigint, @DraftCommentID bigint,
        @DocumentID bigint, @DraftDocumentID bigint,
        @PublishedAt datetime2(3) = SYSUTCDATETIME();

BEGIN TRANSACTION;
INSERT INTO auth.UserAccount (Login, EmailNormalized, PasswordHash)
VALUES (@Login, CONCAT(@Login, N'@example.invalid'), 'test-hash');
SET @UserID = CONVERT(bigint, SCOPE_IDENTITY());

INSERT INTO auth.UserProfile (UserID, DisplayName) VALUES (@UserID, N'Автор');
SET @AuthorID = CONVERT(bigint, SCOPE_IDENTITY());
INSERT INTO auth.UserProfile (UserID, DisplayName) VALUES (@UserID, N'Другой профиль');
SET @OtherAuthorID = CONVERT(bigint, SCOPE_IDENTITY());

INSERT INTO social.Community (OwnerProfileID, CommunityName, Visibility)
VALUES (@AuthorID, N'Закрытое сообщество', 'PRIVATE');
SET @CommunityID = CONVERT(bigint, SCOPE_IDENTITY());
INSERT INTO social.Community (OwnerProfileID, CommunityName, Visibility)
VALUES (@OtherAuthorID, N'Открытое сообщество', 'PUBLIC');
SET @OtherCommunityID = CONVERT(bigint, SCOPE_IDENTITY());

INSERT INTO social.Post (AuthorProfileID, CommunityID, [Status], CreatedAt, PublishedAt)
VALUES (@AuthorID, @CommunityID, 'PUBLISHED', @PublishedAt, @PublishedAt);
SET @PostID = CONVERT(bigint, SCOPE_IDENTITY());
INSERT INTO social.Post (AuthorProfileID, CommunityID, [Status], CreatedAt, PublishedAt)
VALUES (@OtherAuthorID, @OtherCommunityID, 'PUBLISHED', @PublishedAt, @PublishedAt);
SET @OtherPostID = CONVERT(bigint, SCOPE_IDENTITY());

INSERT INTO social.Comment (AuthorProfileID, PostID, [Status], CreatedAt, PublishedAt)
VALUES (@AuthorID, @PostID, 'PUBLISHED', @PublishedAt, @PublishedAt);
SET @CommentID = CONVERT(bigint, SCOPE_IDENTITY());
INSERT INTO social.Comment (AuthorProfileID, PostID) VALUES (@AuthorID, @PostID);
SET @DraftCommentID = CONVERT(bigint, SCOPE_IDENTITY());

INSERT INTO social.Document (PostID, Title) VALUES (@PostID, N'Документ с версией');
SET @DocumentID = CONVERT(bigint, SCOPE_IDENTITY());
INSERT INTO social.DocumentVersion (DocumentID, VersionNo, PlainText)
VALUES (@DocumentID, 1, N'Текст версии');
INSERT INTO social.Document (PostID, Title) VALUES (@PostID, N'Документ без версий');
SET @DraftDocumentID = CONVERT(bigint, SCOPE_IDENTITY());
COMMIT TRANSACTION;

-- Draft comments can change parent and author. Published comments can be hidden.
UPDATE social.Comment
SET AuthorProfileID = @OtherAuthorID, PostID = @OtherPostID
WHERE CommentID = @DraftCommentID;
UPDATE social.Comment SET [Status] = 'HIDDEN' WHERE CommentID = @CommentID;

BEGIN TRY
    UPDATE social.Comment SET AuthorProfileID = @OtherAuthorID WHERE CommentID = @CommentID;
    THROW 51581, N'The trigger allowed a published comment to change author.', 1;
END TRY
BEGIN CATCH
    IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
    IF ERROR_NUMBER() <> 52003 THROW;
END CATCH;

BEGIN TRY
    UPDATE social.Comment SET PublishedAt = DATEADD(second, 1, @PublishedAt)
    WHERE CommentID = @CommentID;
    THROW 51582, N'The trigger allowed the first publication time to change.', 1;
END TRY
BEGIN CATCH
    IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
    IF ERROR_NUMBER() <> 52003 THROW;
END CATCH;

BEGIN TRY
    UPDATE social.Comment SET PublishedAt = NULL WHERE CommentID = @CommentID;
    THROW 51583, N'The trigger allowed the publication time to be erased.', 1;
END TRY
BEGIN CATCH
    IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
    IF ERROR_NUMBER() <> 52003 THROW;
END CATCH;

-- A batched update must not move either of these comments if one is published.
BEGIN TRY
    UPDATE social.Comment
    SET PostID = CASE WHEN CommentID = @CommentID THEN @OtherPostID ELSE @PostID END
    WHERE CommentID IN (@CommentID, @DraftCommentID);
    THROW 51584, N'The trigger allowed a batched update to move a published comment.', 1;
END TRY
BEGIN CATCH
    IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
    IF ERROR_NUMBER() <> 52003 THROW;
END CATCH;

IF NOT EXISTS (SELECT 1 FROM social.Comment WHERE CommentID = @CommentID
    AND PostID = @PostID AND AuthorProfileID = @AuthorID AND PublishedAt = @PublishedAt AND [Status] = 'HIDDEN')
    OR NOT EXISTS (SELECT 1 FROM social.Comment WHERE CommentID = @DraftCommentID
    AND PostID = @OtherPostID AND AuthorProfileID = @OtherAuthorID AND PublishedAt IS NULL)
    THROW 51585, N'The comment trigger made a partial change or blocked an allowed change.', 1;

-- A versionless document can move. A versioned document can be renamed.
UPDATE social.Document SET PostID = @OtherPostID WHERE DocumentID = @DraftDocumentID;
UPDATE social.Document SET Title = N'Новое название' WHERE DocumentID = @DocumentID;

BEGIN TRY
    UPDATE social.Document SET PostID = @OtherPostID WHERE DocumentID = @DocumentID;
    THROW 51586, N'The trigger allowed a document with history to move.', 1;
END TRY
BEGIN CATCH
    IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
    IF ERROR_NUMBER() <> 52004 THROW;
END CATCH;

BEGIN TRY
    UPDATE social.Document
    SET PostID = CASE WHEN DocumentID = @DocumentID THEN @OtherPostID ELSE @PostID END
    WHERE DocumentID IN (@DocumentID, @DraftDocumentID);
    THROW 51587, N'The trigger allowed a batched update to move a versioned document.', 1;
END TRY
BEGIN CATCH
    IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
    IF ERROR_NUMBER() <> 52004 THROW;
END CATCH;

IF NOT EXISTS (SELECT 1 FROM social.Document WHERE DocumentID = @DocumentID
    AND PostID = @PostID AND Title = N'Новое название')
    OR NOT EXISTS (SELECT 1 FROM social.Document WHERE DocumentID = @DraftDocumentID AND PostID = @OtherPostID)
    OR NOT EXISTS (SELECT 1 FROM social.DocumentVersion WHERE DocumentID = @DocumentID AND VersionNo = 1)
    THROW 51588, N'The document trigger made a partial change or blocked an allowed change.', 1;

BEGIN TRANSACTION;
DELETE FROM social.DocumentVersion WHERE DocumentID = @DocumentID;
DELETE FROM social.Document WHERE DocumentID IN (@DocumentID, @DraftDocumentID);
DELETE FROM social.Comment WHERE CommentID IN (@CommentID, @DraftCommentID);
DELETE FROM social.Post WHERE PostID IN (@PostID, @OtherPostID);
DELETE FROM social.Community WHERE CommunityID IN (@CommunityID, @OtherCommunityID);
DELETE FROM auth.UserProfile WHERE ProfileID IN (@AuthorID, @OtherAuthorID);
DELETE FROM auth.UserAccount WHERE UserID = @UserID;
COMMIT TRANSACTION;

PRINT 'PASS: comment and document triggers allow edits and reject forbidden single and batched updates';
GO

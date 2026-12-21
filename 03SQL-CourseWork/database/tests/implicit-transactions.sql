-- Integration test for a new session in a disposable SQL Server database.
SET NOCOUNT ON;
SET XACT_ABORT ON;
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
SET ANSI_PADDING ON;
SET ANSI_WARNINGS ON;
SET ARITHABORT ON;
SET CONCAT_NULL_YIELDS_NULL ON;
SET NUMERIC_ROUNDABORT OFF;
SET IMPLICIT_TRANSACTIONS OFF;

BEGIN TRY
    DECLARE @Login nvarchar(80) = CONCAT(N'implicit-smoke-', NEWID()),
            @UserID bigint, @ProfileID bigint, @CommunityID bigint,
            @PostID bigint, @CommentID bigint, @DocumentID bigint;

    -- The fixtures must be visible before testing a call without an outer transaction.
    BEGIN TRANSACTION;
    INSERT INTO auth.UserAccount (Login, EmailNormalized, PasswordHash)
    VALUES (@Login, CONCAT(@Login, N'@example.invalid'), 'test-hash');
    SET @UserID = CONVERT(bigint, SCOPE_IDENTITY());
    INSERT INTO auth.UserProfile (UserID, DisplayName) VALUES (@UserID, N'Тестовый профиль');
    SET @ProfileID = CONVERT(bigint, SCOPE_IDENTITY());
    INSERT INTO social.Community (OwnerProfileID, CommunityName, Visibility)
    VALUES (@ProfileID, N'Тест транзакций', 'PRIVATE');
    SET @CommunityID = CONVERT(bigint, SCOPE_IDENTITY());
    COMMIT TRANSACTION;

    SET IMPLICIT_TRANSACTIONS ON;

    EXEC social.usp_PublishPost @ProfileID, @CommunityID, N'Тестовый пост', @PostID OUTPUT;
    IF @@TRANCOUNT <> 0 OR (@@OPTIONS & 2) = 0 OR @PostID IS NULL
        THROW 51520, N'Publishing a post changed the caller transaction state.', 1;

    EXEC social.usp_PublishComment @ProfileID, @PostID, N'Тестовый комментарий', @CommentID OUTPUT;
    IF @@TRANCOUNT <> 0 OR (@@OPTIONS & 2) = 0 OR @CommentID IS NULL
        THROW 51521, N'Publishing a comment changed the caller transaction state.', 1;

    EXEC social.usp_SaveDocumentVersion @AuthorProfileID = @ProfileID, @PostID = @PostID,
        @Title = N'Тестовое вложение', @PlainText = N'Текст файла', @DocumentID = @DocumentID OUTPUT;
    IF @@TRANCOUNT <> 0 OR (@@OPTIONS & 2) = 0 OR @DocumentID IS NULL
        THROW 51522, N'Saving a document changed the caller transaction state.', 1;

    SET IMPLICIT_TRANSACTIONS OFF;
    BEGIN TRANSACTION;
    DELETE FROM social.DocumentVersion WHERE DocumentID = @DocumentID;
    DELETE FROM social.Document WHERE DocumentID = @DocumentID;
    DELETE FROM social.CommentRevision WHERE CommentID = @CommentID;
    DELETE FROM social.Comment WHERE CommentID = @CommentID;
    DELETE FROM social.PostRevision WHERE PostID = @PostID;
    DELETE FROM social.Post WHERE PostID = @PostID;
    DELETE FROM social.Community WHERE CommunityID = @CommunityID;
    DELETE FROM auth.UserProfile WHERE ProfileID = @ProfileID;
    DELETE FROM auth.UserAccount WHERE UserID = @UserID;
    COMMIT TRANSACTION;

    PRINT 'PASS: writes commit and preserve the session setting in implicit transaction mode';
END TRY
BEGIN CATCH
    IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
    SET IMPLICIT_TRANSACTIONS OFF;
    THROW;
END CATCH;
GO

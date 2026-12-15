-- Run after installing v2 in a disposable database, with a fresh connection.
SET NOCOUNT ON;
SET XACT_ABORT OFF;
SET IMPLICIT_TRANSACTIONS OFF;

IF @@TRANCOUNT <> 0
    THROW 51540, N'Run the publication trigger test without an outer transaction.', 1;

DECLARE @Login nvarchar(80) = CONCAT(N'post-trigger-', NEWID()),
        @UserID bigint, @AuthorID bigint, @OtherAuthorID bigint,
        @CommunityID bigint, @OtherCommunityID bigint, @PostID bigint, @DraftID bigint,
        @PublishedAt datetime2(3) = SYSUTCDATETIME();

BEGIN TRANSACTION;

INSERT INTO auth.UserAccount (Login, EmailNormalized, PasswordHash)
VALUES (@Login, CONCAT(@Login, N'@example.invalid'), 'test-hash');
SET @UserID = CONVERT(bigint, SCOPE_IDENTITY());

INSERT INTO auth.UserProfile (UserID, DisplayName) VALUES (@UserID, N'Первый профиль');
SET @AuthorID = CONVERT(bigint, SCOPE_IDENTITY());
INSERT INTO auth.UserProfile (UserID, DisplayName) VALUES (@UserID, N'Второй профиль');
SET @OtherAuthorID = CONVERT(bigint, SCOPE_IDENTITY());

INSERT INTO social.Community (OwnerProfileID, CommunityName, Visibility)
VALUES (@AuthorID, N'Исходное сообщество', 'PRIVATE');
SET @CommunityID = CONVERT(bigint, SCOPE_IDENTITY());
INSERT INTO social.Community (OwnerProfileID, CommunityName)
VALUES (@OtherAuthorID, N'Другое сообщество');
SET @OtherCommunityID = CONVERT(bigint, SCOPE_IDENTITY());

INSERT INTO social.Post (AuthorProfileID, CommunityID, [Status], CreatedAt, PublishedAt)
VALUES (@AuthorID, @CommunityID, 'PUBLISHED', @PublishedAt, @PublishedAt);
SET @PostID = CONVERT(bigint, SCOPE_IDENTITY());
INSERT INTO social.Post (AuthorProfileID, CommunityID) VALUES (@AuthorID, @CommunityID);
SET @DraftID = CONVERT(bigint, SCOPE_IDENTITY());

-- Commit the fixtures so that each rejected UPDATE can roll back by itself.
COMMIT TRANSACTION;

UPDATE social.Post
SET AuthorProfileID = @OtherAuthorID, CommunityID = @OtherCommunityID
WHERE PostID = @DraftID;

IF NOT EXISTS (
    SELECT 1 FROM social.Post
    WHERE PostID = @DraftID AND AuthorProfileID = @OtherAuthorID
        AND CommunityID = @OtherCommunityID AND PublishedAt IS NULL
)
    THROW 51541, N'The trigger prevented an allowed draft change.', 1;

BEGIN TRY
    UPDATE social.Post SET AuthorProfileID = @OtherAuthorID WHERE PostID = @PostID;
    THROW 51542, N'The trigger allowed the author of a published post to change.', 1;
END TRY
BEGIN CATCH
    IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
    IF ERROR_NUMBER() <> 52002 THROW;
END CATCH;

BEGIN TRY
    UPDATE social.Post SET PublishedAt = DATEADD(second, 1, @PublishedAt)
    WHERE PostID = @PostID;
    THROW 51544, N'The trigger allowed the publication time to change.', 1;
END TRY
BEGIN CATCH
    IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
    IF ERROR_NUMBER() <> 52002 THROW;
END CATCH;

UPDATE social.Post SET [Status] = 'HIDDEN' WHERE PostID = @PostID;

BEGIN TRY
    UPDATE social.Post SET CommunityID = @OtherCommunityID WHERE PostID = @PostID;
    THROW 51543, N'The trigger allowed a hidden post to move to another community.', 1;
END TRY
BEGIN CATCH
    IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
    IF ERROR_NUMBER() <> 52002 THROW;
END CATCH;

BEGIN TRY
    UPDATE social.Post SET PublishedAt = NULL WHERE PostID = @PostID;
    THROW 51545, N'The trigger allowed the publication time of a hidden post to be erased.', 1;
END TRY
BEGIN CATCH
    IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
    IF ERROR_NUMBER() <> 52002 THROW;
END CATCH;

BEGIN TRY
    UPDATE social.Post
    SET AuthorProfileID = CASE WHEN PostID = @DraftID THEN @AuthorID ELSE @OtherAuthorID END
    WHERE PostID IN (@DraftID, @PostID);
    THROW 51546, N'The trigger allowed a batch to change the author of a hidden post.', 1;
END TRY
BEGIN CATCH
    IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
    IF ERROR_NUMBER() <> 52002 THROW;
END CATCH;

IF NOT EXISTS (
    SELECT 1 FROM social.Post
    WHERE PostID = @PostID AND AuthorProfileID = @AuthorID AND CommunityID = @CommunityID
        AND PublishedAt = @PublishedAt AND [Status] = 'HIDDEN'
) OR NOT EXISTS (
    SELECT 1 FROM social.Post
    WHERE PostID = @DraftID AND AuthorProfileID = @OtherAuthorID AND CommunityID = @OtherCommunityID
)
    THROW 51547, N'The rejected batch made a partial change or hid the wrong post.', 1;

BEGIN TRANSACTION;
DELETE FROM social.Post WHERE PostID IN (@PostID, @DraftID);
DELETE FROM social.Community WHERE CommunityID IN (@CommunityID, @OtherCommunityID);
DELETE FROM auth.UserProfile WHERE ProfileID IN (@AuthorID, @OtherAuthorID);
DELETE FROM auth.UserAccount WHERE UserID = @UserID;
COMMIT TRANSACTION;

PRINT 'PASS: publication trigger protects author, community and time in single and batched updates';
GO

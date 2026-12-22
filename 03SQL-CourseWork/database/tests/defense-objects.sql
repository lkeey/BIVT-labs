-- Demonstrate the scalar function, DML through a view and the cursor.
-- Execute after all schema scripts in a disposable database.
SET NOCOUNT ON;
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
SET ANSI_PADDING ON;
SET ANSI_WARNINGS ON;
SET ARITHABORT ON;
SET CONCAT_NULL_YIELDS_NULL ON;
SET NUMERIC_ROUNDABORT OFF;

BEGIN TRY
    BEGIN TRANSACTION;

    DECLARE @Suffix nvarchar(36) = CONVERT(nvarchar(36), NEWID()),
            @OwnerAccount bigint, @ReaderAccount bigint, @Owner bigint, @Reader bigint,
            @EditableProfile bigint, @PublicCommunity bigint, @PrivateCommunity bigint,
            @EmptyCommunity bigint, @PublicPost bigint, @PrivatePost bigint, @DraftPost bigint;

    INSERT INTO auth.UserAccount (Login, EmailNormalized, PasswordHash)
    VALUES (N'defense-owner-' + @Suffix, N'defense-owner-' + @Suffix + N'@example.invalid', 'test-hash');
    SET @OwnerAccount = CONVERT(bigint, SCOPE_IDENTITY());
    INSERT INTO auth.UserAccount (Login, EmailNormalized, PasswordHash)
    VALUES (N'defense-reader-' + @Suffix, N'defense-reader-' + @Suffix + N'@example.invalid', 'test-hash');
    SET @ReaderAccount = CONVERT(bigint, SCOPE_IDENTITY());

    -- The same view supports INSERT, UPDATE and DELETE on the base table.
    INSERT INTO auth.vw_ProfileEditor (UserID, DisplayName)
    VALUES (@OwnerAccount, N'Временный профиль');
    SELECT @EditableProfile = ProfileID FROM auth.UserProfile WHERE UserID = @OwnerAccount;
    IF @EditableProfile IS NULL OR NOT EXISTS
        (SELECT 1 FROM auth.UserProfile WHERE ProfileID = @EditableProfile AND ProfileVisibility = 'PUBLIC')
        THROW 51610, 'INSERT through the profile view did not reach the base table.', 1;

    UPDATE auth.vw_ProfileEditor SET DisplayName = N'Изменённый профиль', Bio = N'Проверка UPDATE'
    WHERE ProfileID = @EditableProfile;
    IF NOT EXISTS (SELECT 1 FROM auth.UserProfile WHERE ProfileID = @EditableProfile
                   AND DisplayName = N'Изменённый профиль' AND Bio = N'Проверка UPDATE')
        THROW 51611, 'UPDATE through the profile view did not reach the base table.', 1;

    DELETE FROM auth.vw_ProfileEditor WHERE ProfileID = @EditableProfile;
    IF EXISTS (SELECT 1 FROM auth.UserProfile WHERE ProfileID = @EditableProfile)
        THROW 51612, 'DELETE through the profile view did not reach the base table.', 1;

    INSERT INTO auth.UserProfile (UserID, DisplayName) VALUES (@OwnerAccount, N'Владелец');
    SET @Owner = CONVERT(bigint, SCOPE_IDENTITY());
    INSERT INTO auth.UserProfile (UserID, DisplayName) VALUES (@ReaderAccount, N'Читатель');
    SET @Reader = CONVERT(bigint, SCOPE_IDENTITY());

    INSERT INTO social.Community (OwnerProfileID, CommunityName, Visibility)
    VALUES (@Owner, N'Открытое сообщество', 'PUBLIC');
    SET @PublicCommunity = CONVERT(bigint, SCOPE_IDENTITY());
    INSERT INTO social.Community (OwnerProfileID, CommunityName, Visibility)
    VALUES (@Owner, N'Закрытое сообщество', 'PRIVATE');
    SET @PrivateCommunity = CONVERT(bigint, SCOPE_IDENTITY());
    INSERT INTO social.Community (OwnerProfileID, CommunityName, Visibility)
    VALUES (@Owner, N'Пустое сообщество', 'PUBLIC');
    SET @EmptyCommunity = CONVERT(bigint, SCOPE_IDENTITY());

    EXEC social.usp_PublishPost @Owner, @PublicCommunity, N'Открытый пост', @PublicPost OUTPUT;
    EXEC social.usp_PublishPost @Owner, @PrivateCommunity, N'Закрытый пост', @PrivatePost OUTPUT;
    INSERT INTO social.Post (AuthorProfileID, CommunityID, Status)
    VALUES (@Owner, @PublicCommunity, 'DRAFT');
    SET @DraftPost = CONVERT(bigint, SCOPE_IDENTITY());

    IF auth.fn_HasReadAccess(@Reader, @PublicPost) <> 1
        OR auth.fn_HasReadAccess(@Owner, @PrivatePost) <> 1
        OR auth.fn_HasReadAccess(@Reader, @PrivatePost) <> 0
        OR auth.fn_HasReadAccess(@Reader, @DraftPost) <> 0
        THROW 51613, 'The scalar function returned incorrect post access rights.', 1;

    DECLARE @Stats TABLE
    (
        CommunityID bigint,
        CommunityName nvarchar(160),
        PublishedPostCount int
    );
    INSERT INTO @Stats EXEC social.usp_ListCommunityStats @Reader;
    IF NOT EXISTS (SELECT 1 FROM @Stats WHERE CommunityID = @PublicCommunity AND PublishedPostCount = 1)
        OR NOT EXISTS (SELECT 1 FROM @Stats WHERE CommunityID = @EmptyCommunity AND PublishedPostCount = 0)
        OR EXISTS (SELECT 1 FROM @Stats WHERE CommunityID = @PrivateCommunity)
        THROW 51614, 'The cursor returned incorrect public statistics or exposed a private community.', 1;

    DELETE FROM @Stats;
    INSERT INTO @Stats EXEC social.usp_ListCommunityStats @Owner;
    IF NOT EXISTS (SELECT 1 FROM @Stats WHERE CommunityID = @PrivateCommunity AND PublishedPostCount = 1)
        THROW 51615, 'The cursor did not show a private community to its owner.', 1;

    ROLLBACK TRANSACTION;
    PRINT 'PASS: scalar read access, updatable profile view and community statistics cursor';
END TRY
BEGIN CATCH
    IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
    THROW;
END CATCH;
GO

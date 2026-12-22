-- A restricted user can execute the public API of the database and use own profiles.
SET NOCOUNT ON;
SET XACT_ABORT OFF;
SET ANSI_NULLS ON;
SET ANSI_PADDING ON;
SET ANSI_WARNINGS ON;
SET ARITHABORT ON;
SET CONCAT_NULL_YIELDS_NULL ON;
SET QUOTED_IDENTIFIER ON;
SET NUMERIC_ROUNDABORT OFF;

BEGIN TRY
    BEGIN TRANSACTION;

    DECLARE @OwnerAccount bigint, @MemberAccount bigint,
            @Owner bigint, @Member bigint, @Community bigint, @Post bigint;

    INSERT INTO auth.UserAccount (Login, EmailNormalized, PasswordHash)
    VALUES (N'coursework_security_owner', N'coursework-owner@example.invalid', 'test-hash');
    SET @OwnerAccount = SCOPE_IDENTITY();
    INSERT INTO auth.UserAccount (Login, EmailNormalized, PasswordHash)
    VALUES (N'coursework_security_member', N'coursework-member@example.invalid', 'test-hash');
    SET @MemberAccount = SCOPE_IDENTITY();

    INSERT INTO auth.UserProfile (UserID, DisplayName) VALUES (@OwnerAccount, N'Владелец');
    SET @Owner = SCOPE_IDENTITY();
    INSERT INTO auth.UserProfile (UserID, DisplayName) VALUES (@MemberAccount, N'Участник');
    SET @Member = SCOPE_IDENTITY();
    INSERT INTO social.Community (OwnerProfileID, CommunityName, Visibility)
    VALUES (@Owner, N'Закрытое сообщество', 'PRIVATE');
    SET @Community = SCOPE_IDENTITY();
    INSERT INTO social.MemberOf (ProfileID, CommunityID, MemberStatus)
    VALUES (@Member, @Community, 'ACTIVE');
    EXEC social.usp_PublishPost @Owner, @Community, N'Материалы', @Post OUTPUT;

    CREATE USER coursework_security_member WITHOUT LOGIN;
    ALTER ROLE coursework_user ADD MEMBER coursework_security_member;

    EXECUTE AS USER = 'coursework_security_member';

    IF auth.fn_HasReadAccess(@Member, @Post) <> 1
        OR auth.fn_HasReadAccess(@Owner, @Post) <> 0
        THROW 51620, N'Profile authorization failed for the restricted user.', 1;

    IF NOT EXISTS (SELECT 1 FROM auth.fn_CanReadPost(@Member, @Post))
        OR EXISTS (SELECT 1 FROM auth.fn_CanReadPost(@Owner, @Post))
        THROW 51621, N'Table function exposed another account profile.', 1;

    EXEC social.usp_ListFeed @Member;

    BEGIN TRY
        SELECT COUNT(*) FROM social.Post;
        THROW 51622, N'The restricted user can read a base table.', 1;
    END TRY
    BEGIN CATCH
        IF ERROR_NUMBER() <> 229 THROW;
    END CATCH;

    BEGIN TRY
        EXEC social.usp_PublishPost @Owner, @Community, N'Чужой профиль';
        THROW 51623, N'The restricted user published as another account.', 1;
    END TRY
    BEGIN CATCH
        IF ERROR_NUMBER() <> 51001 THROW;
    END CATCH;

    EXEC social.usp_PublishPost @Member, @Community, N'Свой профиль';

    REVERT;
    ROLLBACK TRANSACTION;
    PRINT 'PASS: limited SQL role, own profiles and no direct table access';
END TRY
BEGIN CATCH
    IF USER_NAME() = N'coursework_security_member' REVERT;
    IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
    THROW;
END CATCH;
GO

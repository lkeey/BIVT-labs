/* Web sign-in reuses the service login in UserAccount. */
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
IF OBJECT_ID(N'auth.ExternalIdentity',N'U') IS NOT NULL
    THROW 51225, N'Run migrations/remove-external-identity.sql before updating API sign-in.', 1;
GO

/* Call only after Firebase Admin verifies signature, issuer, audience and expiry. */
CREATE OR ALTER PROCEDURE auth.usp_GetOrCreateFirebaseUser
    @FirebaseUID nvarchar(128),
    @Email nvarchar(254) = NULL,
    @DisplayName nvarchar(120) = NULL
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    IF @FirebaseUID IS NULL OR LEN(@FirebaseUID) NOT BETWEEN 1 AND 128
        THROW 51220, N'Verified Firebase UID is required.', 1;
    IF @DisplayName IS NOT NULL AND LEN(@DisplayName)>120
        THROW 51221, N'Display name is too long.', 1;

    /* The existing fb-* service login is stable across provider email changes. */
    DECLARE @Hash varchar(64)=CONVERT(varchar(64),
        HASHBYTES('SHA2_256',CONVERT(varbinary(max),@FirebaseUID)),2);
    DECLARE @Login nvarchar(80)=CONCAT(N'fb-',@Hash);
    DECLARE @ServiceEmail nvarchar(254)=CONCAT(@Login,N'@identity.invalid');
    DECLARE @UserID bigint, @Status varchar(12),
            @StoredLogin nvarchar(80), @StoredEmail nvarchar(254);
    BEGIN TRY
        BEGIN TRANSACTION;
        SELECT @UserID=UserID, @Status=AccountStatus,
               @StoredLogin=Login, @StoredEmail=EmailNormalized
        FROM auth.UserAccount WITH (UPDLOCK,HOLDLOCK)
        WHERE Login=@Login;
        IF @UserID IS NULL
        BEGIN
            INSERT INTO auth.UserAccount(Login,EmailNormalized,AccountStatus)
            VALUES (@Login,@ServiceEmail,'ACTIVE');
            SET @UserID=CONVERT(bigint,SCOPE_IDENTITY());
            INSERT INTO auth.UserProfile(UserID,DisplayName,ProfileVisibility)
            VALUES (@UserID,
                    COALESCE(NULLIF(LTRIM(RTRIM(@DisplayName)),N''),
                             CONCAT(N'Пользователь ',LEFT(@Hash,8))),
                    'PUBLIC');
        END
        ELSE
        BEGIN
            IF CONVERT(varbinary(160),@StoredLogin) <> CONVERT(varbinary(160),@Login)
               OR CONVERT(varbinary(508),@StoredEmail) <> CONVERT(varbinary(508),@ServiceEmail)
                THROW 51223, N'Service login is already in use.', 1;
            IF @Status <> 'ACTIVE'
                THROW 51222, N'Account is not active.', 1;
        END;
        COMMIT TRANSACTION;
        SELECT @UserID AS UserID;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT>0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH;
END;
GO

/* Assign the backend database user to this role manually; no direct table DML. */
IF DATABASE_PRINCIPAL_ID(N'coursework_api') IS NULL
    CREATE ROLE coursework_api AUTHORIZATION dbo;
GO

GRANT EXECUTE ON OBJECT::auth.usp_GetOrCreateFirebaseUser TO coursework_api;
GRANT EXECUTE ON OBJECT::auth.usp_GetUserProfile TO coursework_api;
GRANT EXECUTE ON OBJECT::social.usp_ListCommunities TO coursework_api;
GRANT EXECUTE ON OBJECT::social.usp_GetCommunity TO coursework_api;
GRANT EXECUTE ON OBJECT::social.usp_CreateCommunity TO coursework_api;
GRANT EXECUTE ON OBJECT::social.usp_RequestMembership TO coursework_api;
GRANT EXECUTE ON OBJECT::social.usp_SetMembership TO coursework_api;
GRANT EXECUTE ON OBJECT::social.usp_LeaveCommunity TO coursework_api;
GRANT EXECUTE ON OBJECT::social.usp_ListPendingMemberships TO coursework_api;
GRANT EXECUTE ON OBJECT::social.usp_SetFollow TO coursework_api;
GRANT EXECUTE ON OBJECT::social.usp_SetReaction TO coursework_api;
GRANT EXECUTE ON OBJECT::social.usp_ModerateContent TO coursework_api;
GRANT EXECUTE ON OBJECT::social.usp_PublishContent TO coursework_api;
GRANT EXECUTE ON OBJECT::social.usp_ListPosts TO coursework_api;
GRANT EXECUTE ON OBJECT::social.usp_GetPost TO coursework_api;
GRANT EXECUTE ON OBJECT::social.usp_ListComments TO coursework_api;
GRANT EXECUTE ON OBJECT::social.usp_GetComment TO coursework_api;
GRANT EXECUTE ON OBJECT::social.usp_SaveDocumentVersion TO coursework_api;
GRANT EXECUTE ON OBJECT::social.usp_CheckDocumentUpload TO coursework_api;
GRANT EXECUTE ON OBJECT::social.usp_ListDocuments TO coursework_api;
GRANT EXECUTE ON OBJECT::social.usp_GetDocument TO coursework_api;
GRANT EXECUTE ON OBJECT::social.usp_GetDocumentFile TO coursework_api;
GRANT EXECUTE ON OBJECT::social.usp_BuildRecommendationFeed TO coursework_api;
GRANT EXECUTE ON OBJECT::social.usp_RevokeContentAccess TO coursework_api;
GO

/* Run on a backed-up database with the API stopped, before reapplying 17-auth-and-roles.sql. */
SET XACT_ABORT ON;

IF OBJECT_ID(N'auth.ExternalIdentity',N'U') IS NOT NULL
BEGIN
    BEGIN TRY
        BEGIN TRANSACTION;

        /* Every linked account must remain reachable by the same service login. */
        IF EXISTS (
            SELECT 1
            FROM auth.ExternalIdentity AS identityMap WITH (TABLOCKX,HOLDLOCK)
            JOIN auth.UserAccount AS account WITH (UPDLOCK,HOLDLOCK)
              ON account.UserID=identityMap.UserID
            CROSS APPLY (VALUES (CONCAT(N'fb-',CONVERT(varchar(64),
                HASHBYTES('SHA2_256',CONVERT(varbinary(max),identityMap.FirebaseUID)),2))))
                AS expected(ServiceLogin)
            WHERE CONVERT(varbinary(160),account.Login) <> CONVERT(varbinary(160),expected.ServiceLogin)
               OR CONVERT(varbinary(508),account.EmailNormalized) <>
                    CONVERT(varbinary(508),CONCAT(expected.ServiceLogin,N'@identity.invalid'))
        )
            THROW 51224, N'The migration cannot preserve one or more service accounts.', 1;

        DROP TABLE auth.ExternalIdentity;
        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT>0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH;
END;
GO

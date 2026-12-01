/* Run with sqlcmd -b and MigrationScript set to the migration's absolute path. */
SET NOCOUNT ON;
SET XACT_ABORT ON;

BEGIN TRANSACTION;

DECLARE @TestUID nvarchar(128)=CONCAT(N'migration-test-',NEWID());
CREATE TABLE #OriginalUser (UserID bigint NOT NULL, FirebaseUID nvarchar(128) NULL);
INSERT INTO #OriginalUser(UserID)
    EXEC auth.usp_GetOrCreateFirebaseUser @FirebaseUID=@TestUID, @DisplayName=N'Учебный пользователь';
UPDATE #OriginalUser SET FirebaseUID=@TestUID;

CREATE TABLE auth.ExternalIdentity
(
    FirebaseUID nvarchar(128) NOT NULL PRIMARY KEY,
    UserID bigint NOT NULL UNIQUE REFERENCES auth.UserAccount(UserID)
);
INSERT INTO auth.ExternalIdentity(FirebaseUID, UserID)
SELECT FirebaseUID, UserID FROM #OriginalUser;
GO

:r "$(MigrationScript)"

IF OBJECT_ID(N'auth.ExternalIdentity',N'U') IS NOT NULL
    THROW 51427, 'Migration did not remove the legacy table.', 1;

DECLARE @TestUID nvarchar(128)=(SELECT FirebaseUID FROM #OriginalUser);
DECLARE @SignedIn TABLE (UserID bigint);
INSERT INTO @SignedIn
    EXEC auth.usp_GetOrCreateFirebaseUser @FirebaseUID=@TestUID;
IF (SELECT COUNT(*) FROM @SignedIn) <> 1
    OR NOT EXISTS (SELECT 1 FROM @SignedIn s JOIN #OriginalUser o ON s.UserID=o.UserID)
    THROW 51428, 'Migration changed the original UserID.', 1;

ROLLBACK TRANSACTION;
GO

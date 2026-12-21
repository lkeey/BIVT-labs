-- Uniqueness for the two subsets, using indexed views as in lab 13.
SET ANSI_NULLS ON;
SET ANSI_PADDING ON;
SET ANSI_WARNINGS ON;
SET ARITHABORT ON;
SET CONCAT_NULL_YIELDS_NULL ON;
SET QUOTED_IDENTIFIER ON;
SET NUMERIC_ROUNDABORT OFF;

IF @@TRANCOUNT <> 0
    THROW 51500, N'Run this schema script without an open transaction.', 1;

BEGIN TRY
    BEGIN TRANSACTION;

    IF OBJECT_ID(N'social.vw_CurrentMemberships', N'V') IS NULL
        EXEC(N'CREATE VIEW social.vw_CurrentMemberships
            WITH SCHEMABINDING
            AS
                SELECT ProfileID, CommunityID
                FROM social.MemberOf
                WHERE EndedAt IS NULL;');

    IF NOT EXISTS
    (
        SELECT 1
        FROM sys.indexes
        WHERE object_id = OBJECT_ID(N'social.vw_CurrentMemberships', N'V')
          AND name = N'UX_MemberOf_Current'
    )
        CREATE UNIQUE CLUSTERED INDEX UX_MemberOf_Current
            ON social.vw_CurrentMemberships (ProfileID, CommunityID);

    IF OBJECT_ID(N'social.vw_DocumentStorageKeys', N'V') IS NULL
        EXEC(N'CREATE VIEW social.vw_DocumentStorageKeys
            WITH SCHEMABINDING
            AS
                SELECT StorageObjectKey
                FROM social.DocumentVersion
                WHERE StorageObjectKey IS NOT NULL;');

    IF NOT EXISTS
    (
        SELECT 1
        FROM sys.indexes
        WHERE object_id = OBJECT_ID(N'social.vw_DocumentStorageKeys', N'V')
          AND name = N'UX_DocumentVersion_Object'
    )
        CREATE UNIQUE CLUSTERED INDEX UX_DocumentVersion_Object
            ON social.vw_DocumentStorageKeys (StorageObjectKey);

    -- Remove the old indexes only after the new ones enforce the same rules.
    IF EXISTS
    (
        SELECT 1
        FROM sys.indexes
        WHERE object_id = OBJECT_ID(N'social.MemberOf', N'U')
          AND name = N'UX_MemberOf_Current'
          AND has_filter = 1
    )
        DROP INDEX UX_MemberOf_Current ON social.MemberOf;

    IF EXISTS
    (
        SELECT 1
        FROM sys.indexes
        WHERE object_id = OBJECT_ID(N'social.DocumentVersion', N'U')
          AND name = N'UX_DocumentVersion_Object'
          AND has_filter = 1
    )
        DROP INDEX UX_DocumentVersion_Object ON social.DocumentVersion;

    WHILE @@TRANCOUNT > 0
        COMMIT TRANSACTION;
END TRY
BEGIN CATCH
    IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
    THROW;
END CATCH;
GO

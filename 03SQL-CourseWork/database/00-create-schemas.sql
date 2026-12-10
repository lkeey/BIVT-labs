/* SQL Server 2025. Run with sqlcmd -b in a NEW dedicated database.
   This is intentionally not a migration: never reset or overwrite a legacy DB. */
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
SET ANSI_PADDING ON;
SET ANSI_WARNINGS ON;
SET ARITHABORT ON;
SET CONCAT_NULL_YIELDS_NULL ON;
SET NUMERIC_ROUNDABORT OFF;
IF COL_LENGTH(N'auth.UserProfile', N'ProfileID') IS NOT NULL
    THROW 51300, N'This database uses the 13-table coursework schema. Use the original web-demo database.', 1;
IF COL_LENGTH(N'social.ContentItem', N'CommunityID') IS NOT NULL
    THROW 51300, N'Pre-3NF coursework schema detected. Use a new database; preserve existing data.', 1;
IF EXISTS (SELECT 1 FROM sys.tables
           WHERE (object_id = OBJECT_ID(N'auth.UserAccount') AND is_node = 1)
              OR schema_id IN (SCHEMA_ID(N'knowledge'), SCHEMA_ID(N'assistant')))
    THROW 51300, N'Legacy coursework schema detected. Use a new database; preserve and migrate old data separately.', 1;
IF COL_LENGTH(N'ops.AuditEvent', N'EntityType') IS NOT NULL
    OR EXISTS (SELECT 1 FROM sys.columns
               WHERE object_id = OBJECT_ID(N'social.DocumentVersion')
                 AND name = N'MimeType' AND is_computed = 0)
    THROW 51300, N'Earlier coursework schema detected. Use a new database; preserve existing data.', 1;
IF SCHEMA_ID(N'auth') IS NULL EXEC(N'CREATE SCHEMA auth AUTHORIZATION dbo;');
IF SCHEMA_ID(N'social') IS NULL EXEC(N'CREATE SCHEMA social AUTHORIZATION dbo;');
IF SCHEMA_ID(N'ops') IS NULL EXEC(N'CREATE SCHEMA ops AUTHORIZATION dbo;');
GO

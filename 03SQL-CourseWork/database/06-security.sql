-- End users work through procedures and functions.
IF DATABASE_PRINCIPAL_ID(N'coursework_user') IS NULL
    CREATE ROLE coursework_user AUTHORIZATION dbo;
GO

GRANT SELECT ON OBJECT::auth.fn_CanReadCommunity TO coursework_user;
GRANT SELECT ON OBJECT::auth.fn_CanPublishInCommunity TO coursework_user;
GRANT SELECT ON OBJECT::auth.fn_CanReadPost TO coursework_user;
GRANT EXECUTE ON OBJECT::auth.fn_HasReadAccess TO coursework_user;

GRANT EXECUTE ON OBJECT::social.usp_ListFeed TO coursework_user;
GRANT EXECUTE ON OBJECT::social.usp_GetDocumentVersion TO coursework_user;
GRANT EXECUTE ON OBJECT::social.usp_PublishPost TO coursework_user;
GRANT EXECUTE ON OBJECT::social.usp_PublishComment TO coursework_user;
GRANT EXECUTE ON OBJECT::social.usp_SaveDocumentVersion TO coursework_user;
GRANT EXECUTE ON OBJECT::social.usp_ListCommunityStats TO coursework_user;
GO

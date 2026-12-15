/* Immutable revisions preserve history; the greatest number is current. */
IF OBJECT_ID(N'social.PostRevision', N'U') IS NULL
BEGIN
    CREATE TABLE social.PostRevision
    (
        RevisionID bigint IDENTITY(1,1) NOT NULL CONSTRAINT PK_PostRevision PRIMARY KEY,
        ContentID bigint NOT NULL,
        RevisionNo int NOT NULL,
        Body nvarchar(max) NOT NULL,
        ChangedAt datetime2(3) NOT NULL CONSTRAINT DF_PostRevision_ChangedAt DEFAULT (SYSUTCDATETIME()),
        CONSTRAINT FK_PostRevision_Content FOREIGN KEY (ContentID) REFERENCES social.Post(ContentID),
        CONSTRAINT UQ_PostRevision_Number UNIQUE (ContentID, RevisionNo),
        CONSTRAINT CK_PostRevision_Number CHECK (RevisionNo > 0),
        CONSTRAINT CK_PostRevision_Body CHECK (DATALENGTH(Body) > 0)
    );
END;
GO

IF OBJECT_ID(N'social.CommentRevision', N'U') IS NULL
BEGIN
    CREATE TABLE social.CommentRevision
    (
        RevisionID bigint IDENTITY(1,1) NOT NULL CONSTRAINT PK_CommentRevision PRIMARY KEY,
        ContentID bigint NOT NULL,
        RevisionNo int NOT NULL,
        Body nvarchar(max) NOT NULL,
        ChangedAt datetime2(3) NOT NULL CONSTRAINT DF_CommentRevision_ChangedAt DEFAULT (SYSUTCDATETIME()),
        CONSTRAINT FK_CommentRevision_Content FOREIGN KEY (ContentID) REFERENCES social.CommentOn(ContentID),
        CONSTRAINT UQ_CommentRevision_Number UNIQUE (ContentID, RevisionNo),
        CONSTRAINT CK_CommentRevision_Number CHECK (RevisionNo > 0),
        CONSTRAINT CK_CommentRevision_Body CHECK (DATALENGTH(Body) > 0)
    );
END;
GO

IF OBJECT_ID(N'social.DocumentDetail', N'U') IS NULL
BEGIN
    CREATE TABLE social.DocumentDetail
    (
        ContentID bigint NOT NULL CONSTRAINT PK_DocumentDetail PRIMARY KEY,
        CommunityID bigint NOT NULL CONSTRAINT FK_DocumentDetail_Community
            REFERENCES social.Community(CommunityID),
        Title nvarchar(250) NOT NULL,
        Description nvarchar(2000) NULL,
        CONSTRAINT FK_DocumentDetail_Content FOREIGN KEY (ContentID) REFERENCES social.ContentItem(ContentID)
    );
END;
GO

/* Both uploaded files and directly entered Russian text are supported. */
IF OBJECT_ID(N'social.DocumentVersion', N'U') IS NULL
BEGIN
    CREATE TABLE social.DocumentVersion
    (
        DocumentVersionID bigint IDENTITY(1,1) NOT NULL CONSTRAINT PK_DocumentVersion PRIMARY KEY,
        ContentID bigint NOT NULL,
        VersionNo int NOT NULL,
        FileName nvarchar(260) NULL,
        MimeType AS CONVERT(varchar(127),
            CASE
                WHEN FileName IS NULL THEN 'text/plain'
                WHEN LOWER(RIGHT(FileName,4)) = N'.pdf' THEN 'application/pdf'
                WHEN LOWER(RIGHT(FileName,5)) = N'.docx' THEN
                    'application/vnd.openxmlformats-officedocument.wordprocessingml.document'
            END),
        FileBytes varbinary(max) NULL,
        PlainText nvarchar(max) NULL,
        CreatedAt datetime2(3) NOT NULL CONSTRAINT DF_DocumentVersion_CreatedAt DEFAULT (SYSUTCDATETIME()),
        CONSTRAINT FK_DocumentVersion_Content FOREIGN KEY (ContentID) REFERENCES social.DocumentDetail(ContentID),
        CONSTRAINT UQ_DocumentVersion_Number UNIQUE (ContentID, VersionNo),
        CONSTRAINT CK_DocumentVersion_Number CHECK (VersionNo > 0),
        CONSTRAINT CK_DocumentVersion_Payload CHECK
            ((FileName IS NULL AND PlainText IS NOT NULL AND FileBytes IS NULL)
             OR (FileName IS NOT NULL AND FileBytes IS NOT NULL AND PlainText IS NULL
                 AND (LOWER(RIGHT(FileName,4)) = N'.pdf'
                      OR LOWER(RIGHT(FileName,5)) = N'.docx'))),
        CONSTRAINT CK_DocumentVersion_Size CHECK
            (COALESCE(DATALENGTH(FileBytes),DATALENGTH(PlainText)) BETWEEN 1 AND 10485760)
    );
END;
GO

CREATE OR ALTER TRIGGER social.trg_Post_CheckContentKind
ON social.Post AFTER INSERT, UPDATE
AS
BEGIN
    SET NOCOUNT ON;
    IF EXISTS (SELECT 1 FROM inserted AS i
        JOIN social.ContentItem AS item ON item.ContentID = i.ContentID
        WHERE item.Kind <> 'POST')
        THROW 51302, N'Content kind does not match subtype.', 1;
END;
GO

CREATE OR ALTER TRIGGER social.trg_CommentOn_CheckContentKind
ON social.CommentOn AFTER INSERT, UPDATE
AS
BEGIN
    SET NOCOUNT ON;
    IF EXISTS (SELECT 1 FROM inserted AS i
        JOIN social.ContentItem AS item ON item.ContentID = i.ContentID
        WHERE item.Kind <> 'COMMENT')
        THROW 51302, N'Content kind does not match subtype.', 1;
END;
GO

CREATE OR ALTER TRIGGER social.trg_DocumentDetail_CheckContentKind
ON social.DocumentDetail AFTER INSERT, UPDATE
AS
BEGIN
    SET NOCOUNT ON;
    IF EXISTS (SELECT 1 FROM inserted AS i
        JOIN social.ContentItem AS item ON item.ContentID = i.ContentID
        WHERE item.Kind <> 'DOCUMENT')
        THROW 51302, N'Content kind does not match subtype.', 1;
END;
GO

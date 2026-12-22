SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO

CREATE OR ALTER TRIGGER social.trg_Post_PreservePublication
ON social.Post
AFTER UPDATE
AS
BEGIN
    SET NOCOUNT ON;

    IF EXISTS
    (
        SELECT 1
        FROM inserted AS i
        JOIN deleted AS d ON d.PostID = i.PostID
        WHERE d.PublishedAt IS NOT NULL
          AND
          (
              i.AuthorProfileID <> d.AuthorProfileID
              OR i.CommunityID <> d.CommunityID
              OR i.PublishedAt IS NULL
              OR i.PublishedAt <> d.PublishedAt
          )
    )
        THROW 52002, N'A published post keeps its author, community and publication time.', 1;
END;
GO

CREATE OR ALTER TRIGGER social.trg_Comment_PreservePublication
ON social.Comment
AFTER UPDATE
AS
BEGIN
    SET NOCOUNT ON;

    IF EXISTS
    (
        SELECT 1
        FROM inserted AS i
        JOIN deleted AS d ON d.CommentID = i.CommentID
        WHERE d.PublishedAt IS NOT NULL
          AND
          (
              i.AuthorProfileID <> d.AuthorProfileID
              OR i.PostID <> d.PostID
              OR i.PublishedAt IS NULL
              OR i.PublishedAt <> d.PublishedAt
          )
    )
        THROW 52003, N'A published comment keeps its author, post and publication time.', 1;
END;
GO

CREATE OR ALTER TRIGGER social.trg_Document_PreservePost
ON social.Document
AFTER UPDATE
AS
BEGIN
    SET NOCOUNT ON;

    IF EXISTS
    (
        SELECT 1
        FROM inserted AS i
        JOIN deleted AS d ON d.DocumentID = i.DocumentID
        JOIN social.DocumentVersion AS v ON v.DocumentID = d.DocumentID
        WHERE i.PostID <> d.PostID
    )
        THROW 52004, N'A document with saved versions keeps its original post.', 1;
END;
GO

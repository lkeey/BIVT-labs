SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO

CREATE OR ALTER TRIGGER social.trg_Post_PreservePublication
ON social.Post
AFTER UPDATE
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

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

/* All reads use live relational ACL, including feed and file downloads. */
CREATE OR ALTER FUNCTION auth.fn_UserCanReadCommunity(@UserID bigint, @CommunityID bigint)
RETURNS TABLE AS RETURN
(
    SELECT CAST(1 AS bit) AS CanRead
    FROM auth.UserAccount AS u
    JOIN social.Community AS c ON c.CommunityID = @CommunityID
    WHERE u.UserID = @UserID AND u.AccountStatus = 'ACTIVE' AND c.Status = 'ACTIVE'
      AND NOT EXISTS (SELECT 1 FROM social.MemberOf AS m
                      WHERE m.UserID = @UserID AND m.CommunityID = @CommunityID
                        AND m.MemberStatus IN ('BLOCKED','BANNED') AND m.EndedAt IS NULL)
      AND (c.Visibility = 'PUBLIC' OR c.OwnerUserID = @UserID
           OR EXISTS (SELECT 1 FROM social.MemberOf AS m
                      WHERE m.UserID = @UserID AND m.CommunityID = @CommunityID
                        AND m.MemberStatus = 'ACTIVE' AND m.EndedAt IS NULL))
);
GO
CREATE OR ALTER FUNCTION auth.fn_UserCanWriteCommunity(@UserID bigint, @CommunityID bigint)
RETURNS TABLE AS RETURN
(
    SELECT CAST(1 AS bit) AS CanWrite
    FROM auth.fn_UserCanReadCommunity(@UserID,@CommunityID) AS readable
    WHERE EXISTS (SELECT 1 FROM social.Community WHERE CommunityID = @CommunityID AND OwnerUserID = @UserID)
       OR EXISTS (SELECT 1 FROM social.MemberOf
                  WHERE UserID = @UserID AND CommunityID = @CommunityID
                    AND MemberStatus = 'ACTIVE' AND EndedAt IS NULL)
);
GO

/* Exactly one subtype supplies the location; the comment inherits its post's location. */
CREATE OR ALTER VIEW social.vContentLocation AS
    SELECT ContentID, CommunityID FROM social.Post
    UNION ALL
    SELECT child.ContentID, parent.CommunityID
    FROM social.CommentOn AS child JOIN social.Post AS parent ON parent.ContentID = child.ParentPostID
    UNION ALL
    SELECT ContentID, CommunityID FROM social.DocumentDetail;
GO
CREATE OR ALTER VIEW social.vCurrentPostRevision AS
SELECT RevisionID, ContentID, RevisionNo, Body, ChangedAt
FROM social.PostRevision AS v
WHERE NOT EXISTS (SELECT 1 FROM social.PostRevision AS newer
                  WHERE newer.ContentID = v.ContentID AND newer.RevisionNo > v.RevisionNo);
GO
CREATE OR ALTER VIEW social.vCurrentCommentRevision AS
SELECT RevisionID, ContentID, RevisionNo, Body, ChangedAt
FROM social.CommentRevision AS v
WHERE NOT EXISTS (SELECT 1 FROM social.CommentRevision AS newer
                  WHERE newer.ContentID = v.ContentID AND newer.RevisionNo > v.RevisionNo);
GO
CREATE OR ALTER VIEW social.vCurrentDocumentVersion AS
SELECT DocumentVersionID, ContentID, VersionNo, FileName, MimeType, FileBytes, PlainText, CreatedAt, StorageObjectKey
FROM social.DocumentVersion AS v
WHERE NOT EXISTS (SELECT 1 FROM social.DocumentVersion AS newer
                  WHERE newer.ContentID = v.ContentID AND newer.VersionNo > v.VersionNo);
GO

CREATE OR ALTER VIEW social.vAccessibleContent AS
SELECT reader.UserID, item.ContentID, item.Kind, location.CommunityID,
       item.AuthorUserID, item.PublishedAt
FROM auth.UserAccount AS reader
JOIN social.ContentItem AS item ON item.ContentStatus = 'PUBLISHED'
JOIN social.vContentLocation AS location ON location.ContentID = item.ContentID
CROSS APPLY auth.fn_UserCanReadCommunity(reader.UserID,location.CommunityID) AS readable
WHERE reader.AccountStatus = 'ACTIVE'
  AND ((item.Kind = 'POST' AND EXISTS
        (SELECT 1 FROM social.vCurrentPostRevision WHERE ContentID = item.ContentID))
    OR (item.Kind = 'COMMENT' AND EXISTS
        (SELECT 1 FROM social.CommentOn AS link
         JOIN social.ContentItem AS parent ON parent.ContentID = link.ParentPostID
         JOIN social.vCurrentPostRevision AS pr ON pr.ContentID = parent.ContentID
         WHERE link.ContentID = item.ContentID AND parent.ContentStatus = 'PUBLISHED') AND EXISTS
        (SELECT 1 FROM social.vCurrentCommentRevision WHERE ContentID = item.ContentID))
    OR (item.Kind = 'DOCUMENT' AND EXISTS
        (SELECT 1 FROM social.vCurrentDocumentVersion WHERE ContentID = item.ContentID)));
GO

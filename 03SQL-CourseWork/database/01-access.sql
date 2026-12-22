SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO

CREATE OR ALTER FUNCTION auth.fn_CanReadCommunity
(
    @ProfileID bigint,
    @CommunityID bigint
)
RETURNS TABLE
AS
RETURN
(
    SELECT p.ProfileID, c.CommunityID
    FROM auth.UserProfile AS p
    JOIN auth.UserAccount AS a ON a.UserID = p.UserID
    CROSS JOIN social.Community AS c
    WHERE p.ProfileID = @ProfileID
      AND c.CommunityID = @CommunityID
      AND a.AccountStatus = 'ACTIVE'
      -- A restricted database user may use only profiles of their own account.
      AND (ISNULL(IS_MEMBER(N'coursework_user'), 0) = 0 OR a.Login = USER_NAME())
      AND NOT EXISTS
      (
          SELECT 1
          FROM social.MemberOf AS m
          WHERE m.ProfileID = p.ProfileID
            AND m.CommunityID = c.CommunityID
            AND m.EndedAt IS NULL
            AND m.MemberStatus IN ('BLOCKED', 'BANNED')
      )
      AND
      (
          c.Visibility = 'PUBLIC'
          OR c.OwnerProfileID = p.ProfileID
          OR EXISTS
          (
              SELECT 1
              FROM social.MemberOf AS m
              WHERE m.ProfileID = p.ProfileID
                AND m.CommunityID = c.CommunityID
                AND m.EndedAt IS NULL
                AND m.MemberStatus = 'ACTIVE'
          )
      )
);
GO

CREATE OR ALTER FUNCTION auth.fn_CanPublishInCommunity
(
    @ProfileID bigint,
    @CommunityID bigint
)
RETURNS TABLE
AS
RETURN
(
    SELECT access.ProfileID, access.CommunityID
    FROM auth.fn_CanReadCommunity(@ProfileID, @CommunityID) AS access
    JOIN social.Community AS c ON c.CommunityID = access.CommunityID
    WHERE c.OwnerProfileID = access.ProfileID
       OR EXISTS
       (
           SELECT 1
           FROM social.MemberOf AS m
           WHERE m.ProfileID = access.ProfileID
             AND m.CommunityID = access.CommunityID
             AND m.EndedAt IS NULL
             AND m.MemberStatus = 'ACTIVE'
       )
);
GO

CREATE OR ALTER FUNCTION auth.fn_CanReadPost
(
    @ProfileID bigint,
    @PostID bigint
)
RETURNS TABLE
AS
RETURN
(
    SELECT access.ProfileID, p.PostID, p.CommunityID
    FROM social.Post AS p
    CROSS APPLY auth.fn_CanReadCommunity(@ProfileID, p.CommunityID) AS access
    WHERE p.PostID = @PostID
      AND p.Status = 'PUBLISHED'
);
GO

CREATE OR ALTER VIEW social.vw_LatestPostRevision
AS
    SELECT r.PostID, r.RevisionID, r.RevisionNo, r.Body, r.ChangedAt
    FROM social.PostRevision AS r
    JOIN
    (
        SELECT PostID, MAX(RevisionNo) AS RevisionNo
        FROM social.PostRevision
        GROUP BY PostID
    ) AS latest
      ON latest.PostID = r.PostID
     AND latest.RevisionNo = r.RevisionNo;
GO

CREATE OR ALTER PROCEDURE social.usp_ListFeed
    @ProfileID bigint,
    @Limit int = 50
AS
BEGIN
    SET NOCOUNT ON;

    IF @Limit IS NULL OR @Limit NOT BETWEEN 1 AND 100
        THROW 52001, N'Feed limit must be between 1 and 100.', 1;

    SELECT TOP (@Limit)
        p.PostID, p.CommunityID, p.AuthorProfileID, p.PublishedAt,
        latest.RevisionNo, latest.Body
    FROM social.Post AS p
    CROSS APPLY auth.fn_CanReadPost(@ProfileID, p.PostID) AS access
    JOIN social.Community AS c ON c.CommunityID = access.CommunityID
    LEFT JOIN social.[Follow] AS f
      ON f.FollowerProfileID = access.ProfileID
     AND f.FollowedProfileID = p.AuthorProfileID
    LEFT JOIN social.MemberOf AS m
      ON m.ProfileID = access.ProfileID
     AND m.CommunityID = access.CommunityID
     AND m.EndedAt IS NULL
     AND m.MemberStatus = 'ACTIVE'
    JOIN social.vw_LatestPostRevision AS latest ON latest.PostID = p.PostID
    ORDER BY
        CASE WHEN f.FollowedProfileID IS NOT NULL THEN 1 ELSE 0 END DESC,
        CASE WHEN c.OwnerProfileID = access.ProfileID OR m.MembershipID IS NOT NULL THEN 1 ELSE 0 END DESC,
        p.PublishedAt DESC,
        p.PostID DESC;
END;
GO

CREATE OR ALTER PROCEDURE social.usp_GetDocumentVersion
    @ProfileID bigint,
    @DocumentID bigint,
    @VersionNo int = NULL
AS
BEGIN
    SET NOCOUNT ON;

    SELECT
        d.DocumentID, d.PostID, d.Title, d.Description,
        selected.VersionID, selected.VersionNo, selected.FileName,
        selected.StorageObjectKey, selected.PlainText, selected.CreatedAt
    FROM social.Document AS d
    CROSS APPLY auth.fn_CanReadPost(@ProfileID, d.PostID) AS access
    CROSS APPLY
    (
        SELECT TOP (1)
            v.VersionID, v.VersionNo, v.FileName, v.StorageObjectKey, v.PlainText, v.CreatedAt
        FROM social.DocumentVersion AS v
        WHERE v.DocumentID = d.DocumentID
          AND (@VersionNo IS NULL OR v.VersionNo = @VersionNo)
        ORDER BY v.VersionNo DESC
    ) AS selected
    WHERE d.DocumentID = @DocumentID;
END;
GO

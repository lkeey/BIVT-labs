SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO

CREATE OR ALTER FUNCTION auth.fn_HasReadAccess
(
    @ProfileID bigint,
    @PostID bigint
)
RETURNS bit
AS
BEGIN
    IF EXISTS (SELECT 1 FROM auth.fn_CanReadPost(@ProfileID, @PostID))
        RETURN 1;

    RETURN 0;
END;
GO

CREATE OR ALTER VIEW auth.vw_ProfileEditor
AS
    SELECT ProfileID, UserID, DisplayName, Bio, ProfileVisibility, LogoID
    FROM auth.UserProfile;
GO

CREATE OR ALTER PROCEDURE social.usp_ListCommunityStats
    @ProfileID bigint
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @CommunityID bigint, @CommunityName nvarchar(160);
    DECLARE @Stats TABLE
    (
        CommunityID bigint,
        CommunityName nvarchar(160),
        PublishedPostCount int
    );

    -- The cursor iterates only communities accessible to the selected profile.
    DECLARE CommunityCursor CURSOR LOCAL FAST_FORWARD FOR
        SELECT c.CommunityID, c.CommunityName
        FROM social.Community AS c
        CROSS APPLY auth.fn_CanReadCommunity(@ProfileID, c.CommunityID) AS access
        ORDER BY c.CommunityID;

    OPEN CommunityCursor;
    FETCH NEXT FROM CommunityCursor INTO @CommunityID, @CommunityName;

    WHILE @@FETCH_STATUS = 0
    BEGIN
        -- Recheck access while counting, and include communities with no posts.
        INSERT INTO @Stats (CommunityID, CommunityName, PublishedPostCount)
        SELECT access.CommunityID, @CommunityName, COUNT(p.PostID)
        FROM auth.fn_CanReadCommunity(@ProfileID, @CommunityID) AS access
        LEFT JOIN social.Post AS p ON p.CommunityID = access.CommunityID AND p.Status = 'PUBLISHED'
        GROUP BY access.CommunityID;

        FETCH NEXT FROM CommunityCursor INTO @CommunityID, @CommunityName;
    END;

    CLOSE CommunityCursor;
    DEALLOCATE CommunityCursor;

    SELECT CommunityID, CommunityName, PublishedPostCount
    FROM @Stats
    ORDER BY CommunityID;
END;
GO

/* Run after the schema scripts in a disposable SQL Server database with sqlcmd -b.
   Test rows are rolled back. XACT_ABORT is OFF to test individual rejections. */
SET NOCOUNT ON;
SET XACT_ABORT OFF;
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
SET ANSI_PADDING ON;
SET ANSI_WARNINGS ON;
SET ARITHABORT ON;
SET CONCAT_NULL_YIELDS_NULL ON;
SET NUMERIC_ROUNDABORT OFF;

BEGIN TRY
    BEGIN TRANSACTION;

    DECLARE @Tables TABLE (FullName nvarchar(257) NOT NULL PRIMARY KEY);
    INSERT INTO @Tables (FullName) VALUES
        (N'auth.UserAccount'), (N'auth.UserProfile'), (N'social.Community'),
        (N'social.MemberOf'), (N'social.Follow'), (N'social.Post'), (N'social.PostRevision'),
        (N'social.Comment'), (N'social.CommentRevision'), (N'social.Document'),
        (N'social.DocumentVersion'), (N'social.PostReaction'), (N'social.CommentReaction');
    IF (SELECT COUNT(*) FROM sys.tables WHERE is_ms_shipped = 0) <> 13
        OR EXISTS (SELECT 1 FROM @Tables WHERE OBJECT_ID(FullName, N'U') IS NULL)
        THROW 51500, 'Expected exactly the 13 v2 tables.', 1;

    DECLARE @Suffix nvarchar(36) = CONVERT(nvarchar(36), NEWID()),
            @OwnerAccount bigint, @MemberAccount bigint, @Owner bigint, @Member bigint,
            @Sibling bigint, @Community bigint, @Post bigint, @Comment bigint, @Document bigint;
    INSERT INTO auth.UserAccount (Login, EmailNormalized, PasswordHash, AccountStatus)
    VALUES (N'smoke-owner-' + @Suffix, N'owner-' + @Suffix + N'@example.invalid', 'test-hash', 'ACTIVE');
    SET @OwnerAccount = CONVERT(bigint, SCOPE_IDENTITY());
    INSERT INTO auth.UserAccount (Login, EmailNormalized, PasswordHash, AccountStatus)
    VALUES (N'smoke-member-' + @Suffix, N'member-' + @Suffix + N'@example.invalid', 'test-hash', 'ACTIVE');
    SET @MemberAccount = CONVERT(bigint, SCOPE_IDENTITY());

    INSERT INTO auth.UserProfile (UserID, DisplayName, ProfileVisibility, LogoID)
    VALUES (@OwnerAccount, N'Автор', 'PUBLIC', '0123456789abcdef0123456789abcdef');
    SET @Owner = CONVERT(bigint, SCOPE_IDENTITY());
    INSERT INTO auth.UserProfile (UserID, DisplayName, ProfileVisibility)
    VALUES (@MemberAccount, N'Участник', 'PUBLIC');
    SET @Member = CONVERT(bigint, SCOPE_IDENTITY());
    INSERT INTO auth.UserProfile (UserID, DisplayName, ProfileVisibility)
    VALUES (@MemberAccount, N'Другой профиль участника', 'PUBLIC');
    SET @Sibling = CONVERT(bigint, SCOPE_IDENTITY());

    INSERT INTO social.Community (OwnerProfileID, CommunityName, Visibility)
    VALUES (@Owner, N'Закрытое тестовое сообщество', 'PRIVATE');
    SET @Community = CONVERT(bigint, SCOPE_IDENTITY());
    INSERT INTO social.MemberOf (ProfileID, CommunityID, [Role], MemberStatus)
    VALUES (@Member, @Community, 'MEMBER', 'PENDING');

    IF NOT EXISTS (SELECT 1 FROM auth.fn_CanPublishInCommunity(@Owner, @Community))
        OR EXISTS (SELECT 1 FROM auth.fn_CanReadCommunity(@Member, @Community))
        OR EXISTS (SELECT 1 FROM auth.fn_CanReadCommunity(@Sibling, @Community))
        THROW 51501, 'Owner, pending member or outsider has incorrect access.', 1;
    UPDATE social.MemberOf SET MemberStatus = 'ACTIVE'
    WHERE ProfileID = @Member AND CommunityID = @Community;
    IF NOT EXISTS (SELECT 1 FROM auth.fn_CanPublishInCommunity(@Member, @Community))
        OR EXISTS (SELECT 1 FROM auth.fn_CanReadCommunity(@Sibling, @Community))
        THROW 51502, 'Membership must apply to the selected profile only.', 1;

    BEGIN TRY
        INSERT INTO social.MemberOf (ProfileID, CommunityID, [Role], MemberStatus)
        VALUES (@Member, @Community, 'MEMBER', 'PENDING');
        THROW 51560, 'A profile has multiple current memberships in one community.', 1;
    END TRY
    BEGIN CATCH
        IF ERROR_NUMBER() NOT IN (2601, 2627) THROW;
    END CATCH;
    INSERT INTO social.MemberOf (ProfileID, CommunityID, MemberStatus, JoinedAt, EndedAt)
    VALUES (@Member, @Community, 'LEFT', '20260101', '20260102'),
           (@Member, @Community, 'LEFT', '20260101', '20260102');
    IF (SELECT COUNT(*) FROM social.MemberOf WHERE ProfileID = @Member AND CommunityID = @Community) <> 3
        THROW 51561, 'Completed memberships with the same dates must be kept alongside the current one.', 1;

    EXEC social.usp_PublishPost @Owner, @Community, N'Пост: редакция 1', @Post OUTPUT;
    EXEC social.usp_PublishPost @Owner, @Community, N'Пост: редакция 2', @Post OUTPUT;
    EXEC social.usp_PublishComment @Member, @Post, N'Комментарий: редакция 1', @Comment OUTPUT;
    EXEC social.usp_PublishComment @Member, @Post, N'Комментарий: редакция 2', @Comment OUTPUT;

    IF NOT EXISTS (SELECT 1 FROM social.Post WHERE PostID = @Post AND AuthorProfileID = @Owner AND Status = 'PUBLISHED')
        OR (SELECT COUNT(*) FROM social.PostRevision WHERE PostID = @Post) <> 2
        OR NOT EXISTS (SELECT 1 FROM social.PostRevision WHERE PostID = @Post AND RevisionNo = 1 AND Body = N'Пост: редакция 1')
        THROW 51503, 'Editing a post must preserve the author and original revision.', 1;
    IF NOT EXISTS (SELECT 1 FROM social.Comment WHERE CommentID = @Comment AND AuthorProfileID = @Member AND PostID = @Post)
        OR (SELECT COUNT(*) FROM social.CommentRevision WHERE CommentID = @Comment) <> 2
        OR NOT EXISTS (SELECT 1 FROM social.CommentRevision WHERE CommentID = @Comment AND RevisionNo = 1 AND Body = N'Комментарий: редакция 1')
        OR NOT EXISTS (SELECT 1 FROM social.CommentRevision WHERE CommentID = @Comment AND RevisionNo = 2 AND Body = N'Комментарий: редакция 2')
        THROW 51504, 'Editing a comment must preserve its parent and original revision.', 1;

    IF (SELECT COUNT(*) FROM social.vw_LatestPostRevision WHERE PostID = @Post) <> 1
        OR NOT EXISTS
        (
            SELECT 1 FROM social.vw_LatestPostRevision
            WHERE PostID = @Post AND RevisionNo = 2 AND Body = N'Пост: редакция 2'
        )
        THROW 51519, 'The view must return exactly the latest post revision.', 1;

    DECLARE @FileKey varchar(80) = 'documents/abcd0123abcd0123abcd0123abcd0123';
    EXEC social.usp_SaveDocumentVersion @AuthorProfileID = @Owner, @PostID = @Post,
        @Title = N'Документ к посту', @PlainText = N'Первая версия', @DocumentID = @Document OUTPUT;
    EXEC social.usp_SaveDocumentVersion @AuthorProfileID = @Owner, @PostID = @Post,
        @Title = N'Документ к посту', @FileName = N'attachment.pdf',
        @StorageObjectKey = @FileKey, @DocumentID = @Document OUTPUT;
    IF NOT EXISTS (SELECT 1 FROM social.Document WHERE DocumentID = @Document AND PostID = @Post)
        OR (SELECT COUNT(*) FROM social.DocumentVersion WHERE DocumentID = @Document) <> 2
        THROW 51505, 'Document must belong to a post and retain its versions.', 1;

    DECLARE @Versions TABLE (
        DocumentID bigint, PostID bigint, Title nvarchar(250), [Description] nvarchar(2000),
        VersionID bigint, VersionNo int, FileName nvarchar(260), StorageObjectKey varchar(80),
        PlainText nvarchar(max), CreatedAt datetime2(3)
    );
    INSERT INTO @Versions EXEC social.usp_GetDocumentVersion @Member, @Document;
    IF (SELECT COUNT(*) FROM @Versions) <> 1
        OR NOT EXISTS (SELECT 1 FROM @Versions WHERE PostID = @Post AND VersionNo = 2 AND StorageObjectKey = @FileKey)
        THROW 51506, 'An active member did not receive the latest document version.', 1;
    DELETE FROM @Versions;
    INSERT INTO @Versions EXEC social.usp_GetDocumentVersion @Member, @Document, 1;
    IF (SELECT COUNT(*) FROM @Versions) <> 1
        OR NOT EXISTS (SELECT 1 FROM @Versions WHERE VersionNo = 1 AND PlainText = N'Первая версия')
        THROW 51507, 'The original document version was lost.', 1;
    DELETE FROM @Versions;
    INSERT INTO @Versions EXEC social.usp_GetDocumentVersion @Sibling, @Document;
    IF EXISTS (SELECT 1 FROM @Versions)
        THROW 51508, 'A sibling profile can read a private attachment.', 1;

    INSERT INTO social.Follow (FollowerProfileID, FollowedProfileID)
    VALUES (@Member, @Owner), (@Sibling, @Owner);
    INSERT INTO social.PostReaction (ProfileID, PostID, ReactionType)
    VALUES (@Member, @Post, 'LIKE'), (@Owner, @Post, 'HELPFUL');
    INSERT INTO social.CommentReaction (ProfileID, CommentID, ReactionType)
    VALUES (@Owner, @Comment, 'LIKE');
    UPDATE social.PostReaction SET ReactionType = 'HELPFUL' WHERE ProfileID = @Member AND PostID = @Post;

    DECLARE @Feed TABLE (
        PostID bigint, CommunityID bigint, AuthorProfileID bigint, PublishedAt datetime2(3),
        RevisionNo int, Body nvarchar(max)
    );
    INSERT INTO @Feed EXEC social.usp_ListFeed @Member;
    IF NOT EXISTS (SELECT 1 FROM @Feed WHERE PostID = @Post AND RevisionNo = 2 AND Body = N'Пост: редакция 2')
        THROW 51509, 'Feed did not return the latest text of the accessible post.', 1;
    DELETE FROM @Feed;
    INSERT INTO @Feed EXEC social.usp_ListFeed @Sibling;
    IF EXISTS (SELECT 1 FROM @Feed WHERE PostID = @Post)
        THROW 51510, 'A private followed post leaked into the sibling profile feed.', 1;

    BEGIN TRY
        DECLARE @DeniedComment bigint;
        EXEC social.usp_PublishComment @Sibling, @Post, N'Недопустимый комментарий', @DeniedComment OUTPUT;
        THROW 51511, 'A profile without membership published to a private post.', 1;
    END TRY
    BEGIN CATCH
        IF ERROR_NUMBER() <> 51002 THROW;
    END CATCH;
    BEGIN TRY
        UPDATE social.Document SET PostID = -1 WHERE DocumentID = @Document;
        THROW 51512, 'A document was attached to a nonexistent post.', 1;
    END TRY
    BEGIN CATCH
        IF ERROR_NUMBER() <> 547 THROW;
    END CATCH;
    BEGIN TRY
        DECLARE @InvalidKey varchar(80) = 'documents/abcd0123abcd0123abcd0123abcd0124';
        INSERT INTO social.DocumentVersion (DocumentID, VersionNo, FileName, StorageObjectKey, PlainText)
        VALUES (@Document, 3, N'attachment.pdf', @InvalidKey, N'Недопустимый двойной источник');
        THROW 51513, 'A document version accepted both a file and text.', 1;
    END TRY
    BEGIN CATCH
        IF ERROR_NUMBER() <> 547 THROW;
    END CATCH;
    BEGIN TRY
        INSERT INTO social.Follow (FollowerProfileID, FollowedProfileID) VALUES (@Member, @Member);
        THROW 51514, 'A profile followed itself.', 1;
    END TRY
    BEGIN CATCH
        IF ERROR_NUMBER() <> 547 THROW;
    END CATCH;
    BEGIN TRY
        INSERT INTO social.PostReaction (ProfileID, PostID, ReactionType) VALUES (@Member, @Post, 'LIKE');
        THROW 51515, 'A profile has multiple reactions to one post.', 1;
    END TRY
    BEGIN CATCH
        IF ERROR_NUMBER() NOT IN (2601, 2627) THROW;
    END CATCH;

    -- A failed first revision must leave neither a parent nor a revision behind.
    BEGIN TRY
        EXEC social.usp_PublishPost @Owner, @Community, N' ';
        THROW 51562, 'A post accepted an empty first revision.', 1;
    END TRY
    BEGIN CATCH
        IF ERROR_NUMBER() <> 547 THROW;
    END CATCH;
    IF (SELECT COUNT(*) FROM social.Post WHERE CommunityID = @Community) <> 1
        OR (SELECT COUNT(*) FROM social.PostRevision WHERE PostID = @Post) <> 2
        THROW 51563, 'A failed first revision changed the posts or revisions.', 1;

    BEGIN TRY
        EXEC social.usp_PublishComment @Member, @Post, N' ';
        THROW 51564, 'A comment accepted an empty first revision.', 1;
    END TRY
    BEGIN CATCH
        IF ERROR_NUMBER() <> 547 THROW;
    END CATCH;
    IF (SELECT COUNT(*) FROM social.Comment WHERE PostID = @Post) <> 1
        OR (SELECT COUNT(*) FROM social.CommentRevision WHERE CommentID = @Comment) <> 2
        THROW 51565, 'A failed first revision changed the comments or revisions.', 1;

    BEGIN TRY
        EXEC social.usp_SaveDocumentVersion @AuthorProfileID = @Owner, @PostID = @Post,
            @Title = N'Другой документ', @FileName = N'attachment.pdf', @StorageObjectKey = @FileKey;
        THROW 51566, 'A second document reused an existing storage key.', 1;
    END TRY
    BEGIN CATCH
        IF ERROR_NUMBER() NOT IN (2601, 2627) THROW;
    END CATCH;
    IF (SELECT COUNT(*) FROM social.Document WHERE PostID = @Post) <> 1
        OR (SELECT COUNT(*) FROM social.DocumentVersion WHERE DocumentID = @Document) <> 2
        THROW 51567, 'A failed first version changed the documents or versions.', 1;

    BEGIN TRY
        EXEC social.usp_SaveDocumentVersion @AuthorProfileID = @Owner, @PostID = @Post,
            @Title = N' ', @Description = N'Новое описание',
            @PlainText = N'Допустимый текст', @DocumentID = @Document;
        THROW 51568, 'A document update accepted an empty title.', 1;
    END TRY
    BEGIN CATCH
        IF ERROR_NUMBER() <> 547 THROW;
    END CATCH;
    IF NOT EXISTS
    (
        SELECT 1 FROM social.Document
        WHERE DocumentID = @Document AND Title = N'Документ к посту' AND [Description] IS NULL
    )
        OR (SELECT COUNT(*) FROM social.DocumentVersion WHERE DocumentID = @Document) <> 2
        THROW 51569, 'A failed new version changed the existing document or its history.', 1;

    -- Several text versions may omit the storage key.
    INSERT INTO social.DocumentVersion (DocumentID, VersionNo, PlainText)
    VALUES (@Document, 3, N'Ещё одна текстовая версия');
    IF (SELECT COUNT(*) FROM social.DocumentVersion WHERE DocumentID = @Document AND StorageObjectKey IS NULL) <> 2
        THROW 51570, 'Text versions must support multiple NULL storage keys.', 1;

    UPDATE auth.UserAccount SET AccountStatus = 'BLOCKED' WHERE UserID = @MemberAccount;
    INSERT INTO @Versions EXEC social.usp_GetDocumentVersion @Member, @Document;
    IF EXISTS (SELECT 1 FROM @Versions)
        THROW 51516, 'A blocked account still reads through its active member profile.', 1;

    UPDATE social.Post SET Status = 'HIDDEN' WHERE PostID = @Post;
    INSERT INTO @Versions EXEC social.usp_GetDocumentVersion @Owner, @Document;
    IF EXISTS (SELECT 1 FROM @Versions)
        OR (SELECT COUNT(*) FROM social.DocumentVersion WHERE DocumentID = @Document) <> 3
        THROW 51517, 'Hiding a post must hide its attachment and preserve the versions.', 1;

    IF @@TRANCOUNT <> 1
        THROW 51518, 'Nested procedures changed the caller transaction count.', 1;
    ROLLBACK TRANSACTION;
    PRINT 'PASS: 13 tables, profile access, revisions, unique keys, rollback, follow and reactions';
END TRY
BEGIN CATCH
    IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
    THROW;
END CATCH;
GO

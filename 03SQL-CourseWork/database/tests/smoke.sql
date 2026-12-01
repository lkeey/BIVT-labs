/* Run after schema installation, in a disposable coursework database.
   All test data rolls back. Errors fail sqlcmd -b. */
SET NOCOUNT ON;
SET XACT_ABORT ON;
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
SET ANSI_PADDING ON;
SET ANSI_WARNINGS ON;
SET ARITHABORT ON;
SET CONCAT_NULL_YIELDS_NULL ON;
SET NUMERIC_ROUNDABORT OFF;
BEGIN TRY
    BEGIN TRANSACTION;
    IF (SELECT COUNT(*) FROM sys.tables WHERE is_node=1 OR is_edge=1) <> 2
        THROW 51400, 'Expected exactly two graph tables.', 1;
    IF OBJECT_ID(N'auth.ExternalIdentity',N'U') IS NOT NULL
        THROW 51425, 'The external identity table is part of the old schema.', 1;
    DECLARE @TestUID nvarchar(128)=CONCAT(N'smoke-web-',NEWID());
    DECLARE @SignedIn TABLE (UserID bigint);
    INSERT INTO @SignedIn EXEC auth.usp_GetOrCreateFirebaseUser @TestUID,N'old@example.invalid',N'Учебный пользователь';
    INSERT INTO @SignedIn EXEC auth.usp_GetOrCreateFirebaseUser @TestUID,N'new@example.invalid',N'Изменённое имя';
    IF (SELECT COUNT(*) FROM @SignedIn) <> 2
        OR (SELECT COUNT(DISTINCT UserID) FROM @SignedIn) <> 1
        OR NOT EXISTS (
            SELECT 1 FROM auth.UserProfile AS profile
            JOIN @SignedIn AS signedIn ON signedIn.UserID=profile.UserID
            WHERE profile.DisplayName=N'Учебный пользователь')
        THROW 51426, 'Web sign-in must reuse the original SQL user and profile.', 1;
    DECLARE @Suffix nvarchar(36)=CONVERT(nvarchar(36),NEWID()), @Author bigint, @Reader bigint,
            @Community bigint, @Post bigint, @Comment bigint, @Document bigint;
    INSERT INTO auth.UserAccount(Login,EmailNormalized)
    VALUES (N'smoke-author-'+@Suffix,N'author-'+@Suffix+N'@example.invalid');
    SET @Author=CONVERT(bigint,SCOPE_IDENTITY());
    INSERT INTO auth.UserAccount(Login,EmailNormalized)
    VALUES (N'smoke-reader-'+@Suffix,N'reader-'+@Suffix+N'@example.invalid');
    SET @Reader=CONVERT(bigint,SCOPE_IDENTITY());
    IF (SELECT COUNT(*) FROM social.UserNode WHERE UserID IN (@Author,@Reader)) <> 2
        THROW 51401, 'Account trigger did not create graph nodes.', 1;
    INSERT INTO social.Community(OwnerUserID,Slug,CommunityName,Visibility)
    VALUES (@Author,N'smoke-'+@Suffix,N'Smoke private community','PRIVATE');
    SET @Community=CONVERT(bigint,SCOPE_IDENTITY());
    IF EXISTS (SELECT 1 FROM auth.fn_UserCanReadCommunity(@Reader,@Community))
        THROW 51402, 'Private community leaked to outsider.', 1;
    EXEC social.usp_RequestMembership @Reader,@Community;
    IF EXISTS (SELECT 1 FROM auth.fn_UserCanReadCommunity(@Reader,@Community))
        THROW 51403, 'Pending membership grants access.', 1;
    EXEC social.usp_SetMembership @Author,@Community,@Reader,'ACTIVE','MEMBER';
    IF NOT EXISTS (SELECT 1 FROM auth.fn_UserCanReadCommunity(@Reader,@Community))
        THROW 51404, 'Active membership lacks access.', 1;
    DECLARE @Published TABLE(ContentID bigint,RevisionID bigint);
    INSERT INTO @Published EXEC social.usp_PublishContent @Author,@Community,'POST',N'First post';
    SELECT @Post=ContentID FROM @Published;
    DELETE FROM @Published;
    INSERT INTO @Published EXEC social.usp_PublishContent @Reader,@Community,'COMMENT',N'A comment',NULL,@Post;
    SELECT @Comment=ContentID FROM @Published;
    IF NOT EXISTS (SELECT 1 FROM social.CommentOn WHERE ContentID=@Comment AND ParentPostID=@Post)
       OR NOT EXISTS (SELECT 1 FROM social.vContentLocation WHERE ContentID=@Comment AND CommunityID=@Community)
        THROW 51405, 'Comment must inherit its parent post community.', 1;
    DELETE FROM @Published;
    INSERT INTO @Published EXEC social.usp_PublishContent @Reader,@Community,'COMMENT',N'Edited comment',NULL,@Post,@Comment;
    IF (SELECT COUNT(*) FROM social.CommentRevision WHERE ContentID=@Comment) <> 2
       OR NOT EXISTS (SELECT 1 FROM social.vCurrentCommentRevision WHERE ContentID=@Comment AND Body=N'Edited comment' AND RevisionNo=2)
        THROW 51414, 'Comment history or current revision was not preserved.', 1;
    DELETE FROM @Published;
    INSERT INTO @Published EXEC social.usp_PublishContent @Author,@Community,'POST',N'Edited post',NULL,NULL,@Post;
    IF (SELECT COUNT(*) FROM social.PostRevision WHERE ContentID=@Post) <> 2
       OR NOT EXISTS (SELECT 1 FROM social.vCurrentPostRevision WHERE ContentID=@Post AND Body=N'Edited post' AND RevisionNo=2)
        THROW 51415, 'Post history or current revision was not preserved.', 1;
    EXEC social.usp_SetReaction @Reader,@Post,'LIKE';
    EXEC social.usp_SetReaction @Reader,@Post,'HELPFUL';
    IF (SELECT COUNT(*) FROM social.ReactTo WHERE UserID=@Reader AND ContentID=@Post) <> 1
        THROW 51406, 'Reaction upsert duplicated a row.', 1;
    EXEC social.usp_SetFollow @Reader,@Author,1;
    EXEC social.usp_SetFollow @Reader,@Author,1;
    DECLARE @Feed TABLE([Rank] bigint,ContentID bigint,Kind varchar(8),Score decimal(9,6),
        ReasonCode varchar(40),ReasonText nvarchar(500),CommunityID bigint,AuthorUserID bigint);
    INSERT INTO @Feed EXEC social.usp_BuildRecommendationFeed @Reader,50;
    IF NOT EXISTS (SELECT 1 FROM @Feed WHERE ContentID=@Post AND ReasonCode='FOLLOWED_AUTHOR')
        THROW 51407, 'Followed author absent from accessible feed.', 1;
    DECLARE @Saved TABLE(ContentID bigint,DocumentVersionID bigint);
    INSERT INTO @Saved EXEC social.usp_SaveDocumentVersion @Author,@Community,NULL,N'Original',N'demo.pdf','application/pdf',0x255044462D,NULL;
    SELECT @Document=ContentID FROM @Saved;
    DELETE FROM @Saved;
    INSERT INTO @Saved EXEC social.usp_SaveDocumentVersion @Author,@Community,@Document,N'Updated',N'demo.PDF','application/pdf',0x255044462D32,NULL;
    IF (SELECT COUNT(*) FROM social.DocumentVersion WHERE ContentID=@Document) <> 2
        THROW 51408, 'Document history was not preserved.', 1;
    IF NOT EXISTS (SELECT 1 FROM social.DocumentVersion WHERE ContentID=@Document AND VersionNo=1 AND FileBytes=0x255044462D)
        THROW 51409, 'Original document bytes changed.', 1;
    /* An existing document, even in the same community, cannot be a parent. */
    SET XACT_ABORT OFF;
    BEGIN TRY
        UPDATE social.CommentOn SET ParentPostID=@Document WHERE ContentID=@Comment;
        THROW 51416, 'Document was accepted as comment parent.', 1;
    END TRY
    BEGIN CATCH
        IF ERROR_NUMBER() <> 547 THROW;
    END CATCH;
    SET XACT_ABORT ON;
    DECLARE @Download TABLE(DocumentVersionID bigint,FileName nvarchar(260),MimeType varchar(127),
        SizeBytes bigint,SHA256 binary(32),FileBytes varbinary(max),PlainText nvarchar(max),StorageObjectKey varchar(80));
    INSERT INTO @Download EXEC social.usp_GetDocumentFile @Reader,@Document;
    IF NOT EXISTS (SELECT 1 FROM @Download WHERE FileName=N'demo.PDF'
        AND MimeType='application/pdf' AND FileBytes=0x255044462D32 AND SizeBytes=6
        AND SHA256=HASHBYTES('SHA2_256',0x255044462D32))
        THROW 51417, 'Download did not return latest bytes and computed metadata.', 1;
    IF NOT EXISTS (SELECT 1 FROM ops.AuditEvent
                   WHERE ActorUserID=@Author AND EventType='UPLOAD' AND EntityID=@Document)
        THROW 51421, 'Upload was not recorded in the audit log.', 1;
    DELETE FROM @Saved;
    INSERT INTO @Saved EXEC social.usp_SaveDocumentVersion
        @Author,@Community,NULL,N'Text note',N'','text/plain',NULL,N'Plain text';
    IF NOT EXISTS (SELECT 1 FROM social.DocumentVersion AS version
                   JOIN @Saved AS saved ON saved.DocumentVersionID=version.DocumentVersionID
                   WHERE version.FileName IS NULL AND version.MimeType='text/plain'
                     AND version.PlainText=N'Plain text')
        THROW 51422, 'Text note was not saved with computed MIME type.', 1;
    DECLARE @Image bigint;
    DECLARE @UploadAccess TABLE(CanUpload bit);
    INSERT INTO @UploadAccess EXEC social.usp_CheckDocumentUpload @Author,@Community,@Document;
    IF NOT EXISTS (SELECT 1 FROM @UploadAccess WHERE CanUpload=1)
        THROW 51423, 'Document author cannot upload a new image version.', 1;
    DELETE FROM @UploadAccess;
    INSERT INTO @UploadAccess EXEC social.usp_CheckDocumentUpload @Reader,@Community,@Document;
    IF EXISTS (SELECT 1 FROM @UploadAccess)
        THROW 51424, 'A member can upload a version of another author''s document.', 1;
    DELETE FROM @Saved;
    INSERT INTO @Saved EXEC social.usp_SaveDocumentVersion
        @Author,@Community,NULL,N'Image',N'picture.JPEG','image/jpeg',NULL,NULL,'documents/0123456789abcdef0123456789abcdef';
    SELECT @Image=ContentID FROM @Saved;
    DELETE FROM @Download;
    INSERT INTO @Download EXEC social.usp_GetDocumentFile @Reader,@Image;
    IF NOT EXISTS (SELECT 1 FROM @Download WHERE MimeType='image/jpeg'
        AND StorageObjectKey='documents/0123456789abcdef0123456789abcdef'
        AND FileBytes IS NULL AND PlainText IS NULL AND SizeBytes IS NULL AND SHA256 IS NULL)
        THROW 51425, 'Image storage reference or download metadata is wrong.', 1;
    EXEC social.usp_SetMembership @Author,@Community,@Reader,'BLOCKED','MEMBER';
    IF EXISTS (SELECT 1 FROM social.vAccessibleContent WHERE UserID=@Reader AND CommunityID=@Community)
        THROW 51410, 'Blocked reader can see content.', 1;
    EXEC social.usp_RevokeContentAccess @Author,@Document,'DELETED','DOCUMENT';
    IF EXISTS (SELECT 1 FROM social.vAccessibleContent WHERE ContentID=@Document)
        THROW 51411, 'Deleted document remains accessible.', 1;
    IF (SELECT COUNT(*) FROM social.DocumentVersion WHERE ContentID=@Document) <> 2
        THROW 51412, 'Soft deletion destroyed document versions.', 1;
    EXEC social.usp_ModerateContent @Author,@Post;
    IF EXISTS (SELECT 1 FROM social.vAccessibleContent WHERE ContentID IN (@Post,@Comment))
        THROW 51413, 'Moderated post or comment remains accessible.', 1;
    EXEC social.usp_RevokeContentAccess @Author,@Post,'DELETED','POST';
    IF (SELECT COUNT(*) FROM social.ContentItem WHERE ContentID IN (@Post,@Comment) AND ContentStatus='DELETED') <> 2
        THROW 51419, 'Revocation did not cascade to the comment.', 1;
    DECLARE @OtherCommunity bigint;
    INSERT INTO social.Community(OwnerUserID,Slug,CommunityName)
    VALUES (@Author,N'smoke-other-'+@Suffix,N'Other smoke community');
    SET @OtherCommunity=CONVERT(bigint,SCOPE_IDENTITY());
    UPDATE social.ContentItem SET ContentStatus='PUBLISHED' WHERE ContentID=@Post;
    IF NOT EXISTS (SELECT 1 FROM social.vAccessibleContent WHERE UserID=@Author AND ContentID=@Post)
        THROW 51420, 'Cross-community fixture requires an accessible parent.', 1;
    /* Last negative procedure test: its THROW may doom the outer transaction. */
    BEGIN TRY
        EXEC social.usp_PublishContent @Author,@OtherCommunity,'COMMENT',N'Cross-community',NULL,@Post;
        THROW 51418, 'Cross-community comment was accepted.', 1;
    END TRY
    BEGIN CATCH
        IF ERROR_NUMBER() <> 51005 THROW;
    END CATCH;
    ROLLBACK TRANSACTION;
    PRINT 'PASS: normalized content, history, ACL, graph and computed document metadata';
END TRY
BEGIN CATCH
    IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
    THROW;
END CATCH;
GO

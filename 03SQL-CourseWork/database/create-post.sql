USE CourseworkDemo;
GO

-- Настройки для работы с индексированными представлениями.
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
SET ANSI_PADDING ON;
SET ANSI_WARNINGS ON;
SET ARITHABORT ON;
SET CONCAT_NULL_YIELDS_NULL ON;
SET NUMERIC_ROUNDABORT OFF;

-- Запускать в новом подключении без открытой транзакции.
-- При повторном запуске измените логины и email обоих аккаунтов.
IF @@TRANCOUNT <> 0
    THROW 50000, N'Сначала завершите открытую транзакцию.', 1;

SET IMPLICIT_TRANSACTIONS OFF;

DECLARE @AuthorUserID bigint, @AuthorProfileID bigint,
        @CommentUserID bigint, @CommentProfileID bigint,
        @CommunityID bigint, @PostID bigint, @CommentID bigint,
        @DocumentID bigint;

BEGIN TRY
    BEGIN TRANSACTION;

    -- 1. Создаём аккаунт и профиль автора.
    INSERT INTO auth.UserAccount (Login, EmailNormalized, PasswordHash)
    VALUES (N'lesson_author', N'lesson_author@example.invalid', 'demo-hash');

    SET @AuthorUserID = SCOPE_IDENTITY();

    INSERT INTO auth.UserProfile (UserID, DisplayName)
    VALUES (@AuthorUserID, N'Алексей');

    SET @AuthorProfileID = SCOPE_IDENTITY();

    -- 2. Создаём сообщество, в котором автор сможет публиковать посты.
    INSERT INTO social.Community (OwnerProfileID, CommunityName, Visibility)
    VALUES (@AuthorProfileID, N'Изучаем SQL', 'PUBLIC');

    SET @CommunityID = SCOPE_IDENTITY();

    -- 3. Публикуем пост от имени первого профиля.
    EXEC social.usp_PublishPost
        @AuthorProfileID = @AuthorProfileID,
        @CommunityID = @CommunityID,
        @Body = N'Сегодня изучаем транзакции в SQL Server.',
        @PostID = @PostID OUTPUT;

    -- 4. Прикрепляем документ к посту.
    EXEC social.usp_SaveDocumentVersion
        @AuthorProfileID = @AuthorProfileID,
        @PostID = @PostID,
        @Title = N'Конспект по SQL',
        @PlainText = N'BEGIN TRANSACTION, COMMIT и ROLLBACK.',
        @DocumentID = @DocumentID OUTPUT;

    -- Для файла из Firestore вместо @PlainText передаются @FileName
    -- и @StorageObjectKey с ключом нового, уже загруженного файла.

    -- 5. Создаём аккаунт и профиль второго пользователя.
    INSERT INTO auth.UserAccount (Login, EmailNormalized, PasswordHash)
    VALUES (N'lesson_commenter', N'lesson_commenter@example.invalid', 'demo-hash');

    SET @CommentUserID = SCOPE_IDENTITY();

    INSERT INTO auth.UserProfile (UserID, DisplayName)
    VALUES (@CommentUserID, N'Анна');

    SET @CommentProfileID = SCOPE_IDENTITY();

    -- Второму профилю необходимо стать активным участником сообщества.
    INSERT INTO social.MemberOf (ProfileID, CommunityID, MemberStatus)
    VALUES (@CommentProfileID, @CommunityID, 'ACTIVE');

    -- 6. Второй пользователь комментирует созданный пост.
    EXEC social.usp_PublishComment
        @AuthorProfileID = @CommentProfileID,
        @PostID = @PostID,
        @Body = N'Спасибо за публикацию!',
        @CommentID = @CommentID OUTPUT;

    COMMIT TRANSACTION;
END TRY
BEGIN CATCH
    IF @@TRANCOUNT > 0
        ROLLBACK TRANSACTION;
    THROW;
END CATCH;

-- 7. Проверяем опубликованный пост и комментарий.
SELECT p.PostID, u.DisplayName AS Author, r.Body
FROM social.Post AS p
JOIN auth.UserProfile AS u ON u.ProfileID = p.AuthorProfileID
JOIN social.vw_LatestPostRevision AS r ON r.PostID = p.PostID
WHERE p.PostID = @PostID;

SELECT c.CommentID, c.PostID, u.DisplayName AS Author, r.Body
FROM social.Comment AS c
JOIN auth.UserProfile AS u ON u.ProfileID = c.AuthorProfileID
JOIN social.CommentRevision AS r ON r.CommentID = c.CommentID
WHERE c.CommentID = @CommentID;

-- 8. Второй пользователь получает документ и ленту публикаций.
EXEC social.usp_GetDocumentVersion
    @ProfileID = @CommentProfileID,
    @DocumentID = @DocumentID;

EXEC social.usp_ListFeed @ProfileID = @CommentProfileID;
GO

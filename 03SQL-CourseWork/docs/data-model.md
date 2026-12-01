# SQL Server: реляционная модель в 3НФ и граф подписок

## Таблицы, ключи и функциональные зависимости

В таблице ниже стрелка означает функциональную зависимость: слева стоит
кандидатный ключ, справа перечислены определяемые им факты. Зависимости
выведены из предметных правил и ограничений, а не из совпадений в демоданных.
По этим правилам неключевой атрибут не определяет другой неключевой атрибут
в пределах базовой таблицы.

| Таблица | Кандидатные ключи и хранимые факты |
|---|---|
| `auth.UserAccount` | `UserID`, `Login` и `EmailNormalized` отдельно → идентификаторы, хеш пароля, статус и даты аккаунта. |
| `auth.UserProfile` | `UserID` (PK/FK) → имя для показа, биография, видимость и дата изменения. |
| `auth.ExternalIdentity` | `FirebaseUID` и `UserID` отдельно → привязка текущего Firebase-проекта и дата её создания; обе стороны уникальны. |
| `social.Community` | `CommunityID` и `Slug` отдельно → владелец, название, описание, видимость, статус и дата создания. |
| `social.MemberOf` | `MembershipID` → пользователь, сообщество, статус, роль и период конкретного членства. Пара `(UserID, CommunityID)` уникальна только среди незавершённых членств, не среди исторических. |
| `social.ContentItem` | `ContentID` → тип, автор, состояние и даты материала. |
| `social.Post` | `ContentID` (PK/FK) → сообщество поста. |
| `social.CommentOn` | `ContentID` (PK/FK) → родительский пост. Сообщество в этой таблице не хранится. |
| `social.PostRevision` | `RevisionID` и `(ContentID, RevisionNo)` → текст и время редакции поста. Править может только автор материала. |
| `social.CommentRevision` | `RevisionID` и `(ContentID, RevisionNo)` → текст и время редакции комментария. |
| `social.DocumentDetail` | `ContentID` (PK/FK) → сообщество, заголовок и описание документа. |
| `social.DocumentVersion` | `DocumentVersionID` и `(ContentID, VersionNo)` → имя файла, MIME-тип, исходное содержимое и время сохранения версии. |
| `social.ReactTo` | `(UserID, ContentID)` → тип реакции и дата. Ни пользователь, ни материал сами по себе не определяют реакцию. |
| `ops.AuditEvent` | `AuditEventID` → актор, действие, ссылка на цель, корреляция, время и необязательные детали события. JSON трактуется как единое содержимое события, не как источник данных о пользователях или материалах. |

Итого **14 реляционных таблиц и 2 графовые**. У графа `UserNode` идентифицируется
по `UserID`, а `Follows` хранит направленную пару узлов и дату подписки.
Уникальный индекс на паре запрещает дубликаты, edge constraint ограничивает
типы концов, триггер запрещает подписку на себя.

## Что перестали хранить дважды

- Было: у комментария хранилось собственное сообщество, хотя
  `ContentID комментария → ParentPostID → CommunityID`. Стало: FK
  `CommentOn.ParentPostID → Post.ContentID` гарантирует именно пост,
  сообщество вычисляется через `Post`. Процедура публикации сверяет
  сообщество из запроса с сообществом поста и повторно проверяет ACL после
  получения блокировок. Подтипы проверяют неизменяемый тип базовой записи;
  API создаёт базовую запись, подтип и первую редакцию в одной транзакции.
- Текущая редакция или версия определяется максимальным номером для данного
  материала. Уникальность пары с номером не допускает две текущие версии;
  флаг `IsCurrent` не нужен. Состояние комментария хранится в `ContentItem`,
  а не дублируется в текущей редакции. Готовность документа следует из
  сохранённой версии; значение `READY` формируется в ответе API.
- Размер и SHA-256 документа вычисляются из исходного содержимого. Лимит
  10 МиБ обеспечен ограничением таблицы. Неиспользуемый хеш текста поста удалён.
- Владелец хранится только в `Community.OwnerUserID`. В `MemberOf` роли
  только `ADMIN`, `MODERATOR` и `MEMBER`; `OWNER` формируется при чтении.

Проекции на чтение и SQL Graph не являются копиями фактов в реляционных
таблицах. PostgreSQL-демо оставлено без этих изменений.

## ER-диаграмма

```mermaid
erDiagram
    direction LR
    UserAccount ||--o| UserProfile : profile
    UserAccount ||..o| ExternalIdentity : authentication
    UserAccount ||..o{ Community : owns
    UserAccount ||..o{ MemberOf : joins
    Community ||..o{ MemberOf : members
    UserAccount ||..o{ ContentItem : writes
    ContentItem ||--o| Post : post
    ContentItem ||--o| CommentOn : comment
    ContentItem ||--o| DocumentDetail : document
    Community ||..o{ Post : contains
    Community ||..o{ DocumentDetail : contains
    Post ||..o{ CommentOn : parent
    Post ||..o{ PostRevision : versions
    CommentOn ||..o{ CommentRevision : versions
    DocumentDetail ||..o{ DocumentVersion : versions
    UserAccount ||--o{ ReactTo : reacts
    ContentItem ||--o{ ReactTo : receives
    UserAccount o|..o{ AuditEvent : actor
    UserAccount ||--|| UserNode : graph_projection
    UserNode ||..o{ Follows : source
    UserNode ||..o{ Follows : target
```

[Исполняемая схема и установка](../database/README.md).
Это установка в новую учебную БД; существующие записи не мигрируются и не удаляются.

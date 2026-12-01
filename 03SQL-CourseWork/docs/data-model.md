# SQL Server: реляционная модель в 3НФ и граф подписок

[Полная схема с полями и связями](../architecture/database-model.svg) ·
[Продуктовая схема](../architecture/product-model.svg)

## Таблицы, ключи и функциональные зависимости

Кандидатный ключ — минимальный набор полей, однозначно определяющий строку.
В таблице ниже стрелка показывает, какие данные определяет каждый ключ.
Для 3НФ любая нетривиальная зависимость `X → A` должна удовлетворять одному
из условий: `X` содержит кандидатный ключ или `A` входит хотя бы в один
кандидатный ключ.

**Как это проверить на примерах**

1. **1НФ.** Каждая реакция записывается отдельной строкой с одним типом
   реакции. Список пользователей или реакций внутри одной ячейки не нужен.
2. **2НФ.** В `ReactTo` тип реакции и дата зависят от всей пары
   `(UserID, ContentID)`. По одному пользователю или одному материалу
   определить реакцию нельзя.
3. **3НФ.** Для комментария сообщество определяется в два шага:
   `ContentID → ParentPostID → CommunityID`. В `CommentOn` сохраняем
   только `ParentPostID`. Сообщество берём из `Post` через `JOIN`.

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
| `social.DocumentVersion` | `DocumentVersionID` и `(ContentID, VersionNo)` → имя файла, содержимое в SQL или ключ файла во внешнем хранилище, время сохранения версии. |
| `social.ReactTo` | `(UserID, ContentID)` → тип реакции и дата. Ни пользователь, ни материал сами по себе не определяют реакцию. |
| `ops.AuditEvent` | `AuditEventID` → пользователь, код события, ID цели, корреляция, время и необязательные детали события. JSON трактуется как единое содержимое события, не как источник данных о пользователях или материалах. |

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
- В поддерживаемых загрузках MIME определяется по расширению имени файла,
  у текстовой записи имя отсутствует. `MimeType` — вычисляемый столбец без
  `PERSISTED`. Размер и SHA-256 получаем из содержимого при чтении.
  Ограничение таблицы проверяет расширение и размер содержимого в SQL.
  Go проверяет лимит загрузки: до 900 КиБ в Cloud Firestore на Spark и до 10 МиБ в Cloud Storage.
- У новой файловой версии заполнен `StorageObjectKey` и пусты оба поля с
  содержимым. Ключ относится к одной версии. Фильтрованный уникальный
  индекс запрещает ссылаться на один объект из двух версий.
- В журнале `EventType` определяет тип цели, например `FOLLOW` относится
  к пользователю, а `UPLOAD` — к документу. Храним код события и ID
  цели. Это убирает зависимость `AuditEventID → EventType → EntityType`.
- Владелец хранится только в `Community.OwnerUserID`. В `MemberOf` роли
  только `ADMIN`, `MODERATOR` и `MEMBER`; `OWNER` формируется при чтении.

3НФ здесь проверена для хранимых атрибутов реляционной модели SQL Server
по описанным предметным правилам. Файлы и текст рассматриваются как единые
значения, так как схема работает с ними целиком. Подтипы и первая редакция
создаются вместе через процедуру публикации. Внешние ключи проверяют ссылки
от подтипа к базовой записи. PostgreSQL имеет отдельную модель.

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
    DocumentVersion {
        varchar StorageObjectKey "Ключ файла в Cloud Firestore"
    }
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

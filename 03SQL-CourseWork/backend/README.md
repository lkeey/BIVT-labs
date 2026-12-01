# Go API курсовой

Backend связывает Firebase Authentication с реляционными данными SQL Server.
PostgreSQL остаётся совместимым демонстрационным вариантом. Оба варианта
используют одинаковый HTTP-контракт [`../api/openapi.yaml`](../api/openapi.yaml).

## Запуск

1. Создайте новую учебную БД по [`../database/README.md`](../database/README.md).
   Не применяйте новую схему поверх старой без отдельной миграции и копии данных.
2. Выдайте SQL-пользователю только роль `coursework_api`, а не права администратора.
3. Задайте окружение:

| Переменная | Назначение |
| --- | --- |
| `SQLSERVER_DSN` | SQL Server DSN с проверкой TLS-сертификата |
| `POSTGRES_DSN` или `DATABASE_URL` | Альтернатива SQL Server; не задавайте оба типа БД одновременно |
| `FIREBASE_PROJECT_ID` | `bivt-labs-sql-coursework` для существующего проекта |
| `FIREBASE_WEB_API_KEY` | Публичный Web API key того же проекта из `web/public/config.js` |
| `FIRESTORE_DOCUMENT_PROJECT` | Проект Cloud Firestore для файлов на Spark, например `lkeey-db` |
| `FIRESTORE_EMULATOR_HOST` | Локальный адрес Firestore Emulator, например `127.0.0.1:8080` |
| `FIREBASE_STORAGE_BUCKET` | Имя закрытого bucket Firebase для загрузки файлов в версии на SQL Server, без префикса `gs://` |
| `STORAGE_EMULATOR_HOST` | Локальный адрес Storage Emulator, например `127.0.0.1:9199` |
| `CORS_ORIGIN` | Точный HTTPS origin сайта; локально `http://localhost:8080` |
| `ADDR` / `PORT` | Адрес API; локально `ADDR=:8081`, чтобы не занять порт сайта |
| `MAX_DOCUMENT_BYTES` | От 1 до 10485760, по умолчанию 10 МиБ; учитывайте лимит хостинга |

Из этого каталога:

```sh
go mod download
go run .
```

Секреты БД храните вне Git. Ни worker, ни модель, ни API генерации не нужны.
`GET /healthz` проверяет процесс; `GET /readyz` проверяет соединение с БД.
Маршруты `/api/v1` требуют `Authorization: Bearer <Firebase ID token>`.

## Firebase и безопасность

Сервер проверяет RS256-подпись по опубликованным ключам Google, `aud`, `iss`,
срок действия и время входа. Затем `accounts:lookup` проверяет блокировку и
отзыв токена. Ошибка Firebase закрывает доступ. Только проверенный UID
передаётся в `auth.usp_GetOrCreateFirebaseUser`; числовой ID из запроса
никогда не задаёт личность вызывающего.

### Хранилище документов

На тарифе Spark используется закрытая коллекция `documents` в Cloud Firestore.
Один файл PDF, DOCX, PNG или JPEG размером до 900 КиБ занимает один документ.
В SQL Server хранятся имя файла, номер версии и ключ `documents/<id>`.
Введённый в форму текст хранится в SQL. Перед скачиванием API проверяет доступ
к выбранной версии в SQL.

Для запуска с облачной базой задайте `FIRESTORE_DOCUMENT_PROJECT=lkeey-db`.
Backend использует Google Application Default Credentials с правами на
создание, чтение и удаление документов этого проекта. Правила Firestore
закрывают прямой доступ клиентам. В конфигурации с тарифом Blaze можно
выбрать закрытый Cloud Storage, задав `FIREBASE_STORAGE_BUCKET` вместо
`FIRESTORE_DOCUMENT_PROJECT`.

Если база отклоняет сохранение версии после загрузки, API пробует удалить
объект. При обрыве связи с БД результат иногда неизвестен. Перед очисткой
таких объектов сверяйте ключи с версиями документов, включая исторические.

Для локальной проверки запустите Firestore Emulator из `../web`:

```sh
npx -y firebase-tools@latest emulators:start --only firestore --project demo-coursework
```

В соседнем терминале из каталога backend:

```sh
FIRESTORE_EMULATOR_HOST=127.0.0.1:8080 COURSEWORK_FIRESTORE_TEST_PROJECT=demo-coursework go test -run '^TestFirestoreDocumentStorageEmulatorUnsigned-токены Firebase emulator намеренно не принимаются production API.
Для независимой демонстрации Firebase используйте `web/public/firebase-demo.html`.
Публичный API пока не заявляется настроенным: `backendReady` остаётся false
до проверки реального размещения. Состояние провайдера и доменов необходимо
проверить владельцу в Firebase Console перед показом преподавателю.

## Поведение

- CRUD сообществ, членство, подписки, посты, комментарии, реакции и модерация.
- Документы сохраняются сразу, возвращают `201` и `processingStatus: READY`.
  Для загрузки файлов в версии на SQL Server настройте Cloud Firestore или Cloud Storage.
- Публикация возвращает `contentId` и `revisionId`.
- `social.usp_BuildRecommendationFeed` строит ленту из доступных материалов
  по подпискам, членству и времени; ответы RAG отсутствуют.
- Приватность проверяется SQL при каждом чтении и скачивании.

## Проверки

```sh
go test ./...
go vet ./...
go build ./...
python3 ../tools/verify_contract.py
```

Unit-тесты проверяют удаление AI-маршрутов, обязательность авторизации,
Firebase-подпись, чужой проект, просроченные/отозванные токены и блокировку.
Они не заменяют запуск SQL и настоящий Google popup.
 -v
```

Для учебного показа откройте [тестовый PDF в Firebase Console](https://console.firebase.google.com/project/lkeey-db/firestore/databases/-default-/data/~2Fdocuments~2F00000000000000000000000000000001).
После применения `database/11-demo.sql` найдите демонстрационное сообщество
и сохраните новую версию с ключом этого PDF:

```sql
DECLARE @CommunityID bigint, @AuthorUserID bigint;
SELECT @CommunityID = CommunityID, @AuthorUserID = OwnerUserID
FROM social.Community WHERE Slug = N'demo-databases';

DECLARE @Key varchar(80) = 'documents/00000000000000000000000000000001';
IF NOT EXISTS (SELECT 1 FROM social.DocumentVersion WHERE StorageObjectKey = @Key)
    EXEC social.usp_SaveDocumentVersion
        @AuthorUserID = @AuthorUserID, @CommunityID = @CommunityID,
        @Title = N'Демо PDF', @FileName = N'firestore-demo.pdf',
        @MimeType = 'application/pdf', @StorageObjectKey = @Key;

SELECT FileName, VersionNo, StorageObjectKey, DATALENGTH(FileBytes) AS BytesInSql
FROM social.DocumentVersion WHERE StorageObjectKey = @Key;
```

`BytesInSql` будет `NULL`. В Firestore поле `data` содержит байты PDF,
введённые через консоль в Base64.

Unsigned-токены Firebase emulator намеренно не принимаются production API.
Для независимой демонстрации Firebase используйте `web/public/firebase-demo.html`.
Публичный API пока не заявляется настроенным: `backendReady` остаётся false
до проверки реального размещения. Состояние провайдера и доменов необходимо
проверить владельцу в Firebase Console перед показом преподавателю.

## Поведение

- CRUD сообществ, членство, подписки, посты, комментарии, реакции и модерация.
- Документы сохраняются сразу, возвращают `201` и `processingStatus: READY`.
  Для загрузки файлов в версии на SQL Server настройте Firebase Storage.
- Публикация возвращает `contentId` и `revisionId`.
- `social.usp_BuildRecommendationFeed` строит ленту из доступных материалов
  по подпискам, членству и времени; ответы RAG отсутствуют.
- Приватность проверяется SQL при каждом чтении и скачивании.

## Проверки

```sh
go test ./...
go vet ./...
go build ./...
python3 ../tools/verify_contract.py
```

Unit-тесты проверяют удаление AI-маршрутов, обязательность авторизации,
Firebase-подпись, чужой проект, просроченные/отозванные токены и блокировку.
Они не заменяют запуск SQL и настоящий Google popup.

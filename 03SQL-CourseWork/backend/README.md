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

В версии на SQL Server форма документов отправляет PDF, DOCX, PNG и JPEG
в Firebase Storage через Go API. Соответствующая версия хранит ключ объекта.
Текст, введённый в форму, хранится в SQL. Скачивание файла начинается
с проверки доступа в SQL.

Для облака включите Cloud Storage for Firebase на тарифе Blaze и укажите имя
закрытого bucket. Backend использует Application Default Credentials. Для
его учётной записи достаточно прав `storage.objects.create`,
`storage.objects.get` и `storage.objects.delete` только на этом bucket.
Для Firebase клиентов используйте [правила закрытого доступа](../web/storage.rules)
и ограничьте доступ к bucket через IAM.

Если база отклоняет сохранение версии после загрузки, API пробует удалить
объект. При обрыве связи с БД результат иногда неизвестен. Перед очисткой
таких объектов сверяйте ключи с версиями документов, включая исторические.

Для локальной проверки без облака запустите Storage Emulator из `../web`:

```sh
npx -y firebase-tools@latest emulators:start --only storage --project demo-coursework
```

В соседнем терминале из каталога backend:

```sh
STORAGE_EMULATOR_HOST=127.0.0.1:9199 COURSEWORK_STORAGE_TEST_BUCKET=demo-coursework.appspot.com go test -run '^TestFirebaseStorageEmulator$' -v
```

Для показа из приложения укажите этот же `STORAGE_EMULATOR_HOST`
и `FIREBASE_STORAGE_BUCKET=demo-coursework.appspot.com` перед запуском Go API
с учебной SQL Server. Войдите в приложение, выберите сообщество, загрузите
PDF и скачайте его. В SQL Server выполните:

```sql
SELECT TOP (1) FileName, MimeType, StorageObjectKey, DATALENGTH(FileBytes) AS BytesInSql
FROM social.DocumentVersion
WHERE StorageObjectKey IS NOT NULL
ORDER BY DocumentVersionID DESC;
```

Для загруженного PDF результат покажет ключ `documents/…` и `NULL` в
`BytesInSql`. По этому ключу файл лежит в Storage Emulator.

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

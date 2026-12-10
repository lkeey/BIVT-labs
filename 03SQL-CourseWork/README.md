# Курсовая: реляционная социальная сеть

Учебная модель реализована на SQL Server 2025 и T-SQL. В ней 13 таблиц.
Один аккаунт может иметь несколько независимых профилей. Профили публикуют
посты и комментарии, вступают в сообщества и подписываются друг на друга.
Документы прикрепляются к постам.

## Модели базы данных

[Установка и примеры T-SQL для 13 таблиц](database/v2/README.md)

[![Учебная схема SQL Server · 13 таблиц](architecture/schema-13-tables.png)](architecture/schema-13-tables.png)

Веб-демо работает с [предыдущей схемой из 15 таблиц](architecture/database-model.svg)
и процедурами из [database](database/README.md).

## Хранение документов

В учебной схеме доступ к вложению определяется через его пост. Версия хранит
введённый текст или ключ файла в Firestore. Веб-демо использует следующее
подключение к хранилищу.

Для бесплатной демонстрации PDF, DOCX, PNG и JPEG до 900 КиБ хранятся
в коллекции `documents` закрытой базы Cloud Firestore проекта `lkeey-db`
на тарифе Spark. SQL Server хранит имя файла, номер версии и ключ
`StorageObjectKey`. Введённый в форму текст и прежние файлы, сохранённые
в `FileBytes`, читаются из SQL Server.

[Демонстрационный PDF в Firebase Console](https://console.firebase.google.com/project/lkeey-db/firestore/databases/-default-/data/~2Fdocuments~2F00000000000000000000000000000001) ·
[Настройка и пример T-SQL для защиты](backend/README.md#хранилище-документов).

```mermaid
flowchart LR
    API["Go API"] -->|"Байты файла"| Firestore[("Cloud Firestore · documents")]
    API -->|"Имя, номер версии и ключ"| SQL[("SQL Server · social.DocumentVersion")]
    SQL -.->|StorageObjectKey| Firestore
```

## Изображения профилей

В учебной схеме `UserProfile.LogoID` содержит ID документа
`logos/{id}` в Cloud Firestore проекта `lkeey-db`. Поле `data` хранит
байты PNG, а `mimeType` содержит `image/png`.

## Компоненты

- [database](database/README.md): схема, ограничения, процедуры и учебные данные.
- [backend](backend/README.md): Go HTTP API, Firebase ID token → SQL UserID.
- [web](web/README.md): статический клиент, Firebase Authentication и Hosting.
- [api](api/openapi.yaml): OpenAPI.
- [PostgreSQL](database/postgres/README.md): отдельный совместимый вариант для демо;
  не заменяет SQL Server и не реализует SQL Graph.
- [Модель](docs/data-model.md), [архитектура](docs/architecture.md),
  [план защиты](docs/coursework-outline.md), [запуск](docs/deployment.md).

## Безопасный переход

Установите 13 таблиц в отдельную пустую базу. Для переноса существующих
профилей, публикаций и файлов потребуется отдельная миграция. Инструкция
по запуску текущего веб-демо приведена в [database/README.md](database/README.md).

## Проверки

```sh
cd backend
go mod verify
go test ./...
go vet ./...
go build ./...
cd ..
python tools/verify_contract.py
for file in web/public/*.js; do node --check "$file"; done
```

Для Python-проверки нужен PyYAML. Статические проверки не заменяют применение
T-SQL на SQL Server и проверку операций с правами двух разных пользователей.

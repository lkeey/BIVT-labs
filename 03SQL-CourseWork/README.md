# Курсовая: реляционная социальная сеть

Основная реализация — SQL Server 2025/T-SQL. Пользователи, сообщества, членство,
публикации, комментарии, реакции и версии документов связаны обычными PK/FK.
Один учебный социальный граф содержит **две** SQL Graph таблицы: вершины
пользователей и рёбра подписок. ИИ, RAG, векторов и фоновой индексации нет.

## Модели базы данных

**Схема следующей версии · 13 таблиц.** На ней показаны `PasswordHash` в
аккаунте, `LogoID` в профиле и документы, прикреплённые к постам.

[![Схема следующей версии · 13 таблиц](architecture/schema-13-tables.png)](architecture/schema-13-tables.png)

[Действующая схема SQL Server · 15 таблиц](architecture/database-model.svg) ·
[Обозначения на действующей схеме](architecture/README.md) ·
[Ключи и обоснование 3НФ](docs/data-model.md)

## Хранение документов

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

В схеме следующей версии `UserProfile.LogoID` содержит ID документа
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

Новая схема предназначена для новой пустой учебной базы. Старую базу не удалять:
старые графовые связи и документы требуют отдельной проверенной миграции.
Скрипты останавливаются при обнаружении несовместимой старой схемы.
При переходе сохраняются записи документов и ранее загруженные файлы.
Изменение исходников и PR не означают, что действующая база или сайт обновлены.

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

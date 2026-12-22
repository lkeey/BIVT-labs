# КДЗ по базам данных · Социальная сеть

Вариант №38 «Информационная поддержка работы социальной сети».
Учебная база реализована на **SQL Server 2025 и T-SQL**.
[Установка и запуск проверок](database/README.md) ·
[Обоснование 3НФ](docs/data-model.md) · [Сценарий защиты](docs/coursework-outline.md)

## Финальная схема

[![Финальная ER-схема SQL Server — 13 таблиц, поля и связи](architecture/schema-13-tables.png)](architecture/schema-13-tables.png)

В схеме `auth` находятся аккаунты и профили. Один аккаунт может иметь
несколько профилей. К профилю относятся авторство, членство, подписки и реакции.

В схеме `social` находятся сообщества и публикации. Пост принадлежит
сообществу, а комментарии и документы принадлежат посту. Версии сохраняются
отдельными строками. Версия документа содержит введённый текст или пару
`FileName` и `StorageObjectKey`. Для файлов предусмотрены ключи Firestore
вида `documents/{id}`, для аватаров — `LogoID`, соответствующий идентификатору
в коллекции `logos`.

## Файлы в Firestore

В проекте `lkeey-db` хранятся демонстрационные файлы в двух коллекциях.

- [logos](https://console.firebase.google.com/project/lkeey-db/firestore/databases/-default-/data/~2Flogos) — два PNG-аватара Ивана и Анны.
- [documents](https://console.firebase.google.com/project/lkeey-db/firestore/databases/-default-/data/~2Fdocuments) — три PDF-файла для версий учебных документов.

Файл представлен полем `data` с содержимым в Base64 и строкой `mimeType`.
В `run.sql` идентификаторы аватаров и ключи трёх файлов записываются в
соответствующие строки SQL Server.

## Объекты T-SQL

| Объект | Пример в проекте | Назначение |
| --- | --- | --- |
| Таблицы | `UserAccount`, `Post`, `DocumentVersion` | 13 таблиц с первичными и внешними ключами и проверками значений |
| Процедуры (6) | `social.usp_PublishPost`, `social.usp_ListCommunityStats` | Публикация с сохранением редакции и статистика доступных сообществ с курсором |
| Функции (4) | `auth.fn_CanReadPost`, `auth.fn_HasReadAccess` | Табличная и скалярная проверки доступа конкретного профиля |
| Представления (4) | `social.vw_LatestPostRevision`, `auth.vw_ProfileEditor` | Последняя редакция поста и изменяемое представление профилей |
| Триггеры (3) | `social.trg_Post_PreservePublication`, `social.trg_Comment_PreservePublication`, `social.trg_Document_PreservePost` | Целостность связей и истории опубликованных материалов |

## Запуск

Для защиты выполните целиком [database/run.sql](database/run.sql) на SQL Server
2025. Скрипт создаёт базу `CourseworkDemo`, устанавливает все объекты и
заполняет её демонстрационными данными. В конце выводятся запросы для показа.
[Порядок запуска и отдельные тесты](database/README.md).

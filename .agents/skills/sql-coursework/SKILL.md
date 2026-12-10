---
name: sql-coursework
description: Изменение реляционной модели SQL Server и PostgreSQL-демо в 03SQL-CourseWork.
---
# Работа над SQL-курсовой

1. Прочитайте AGENTS.md, database/README.md и docs/architecture.md.
2. Учебная модель SQL Server из 13 таблиц находится в `database/v2/`. Для изменений в ней сверяйте схему, T-SQL-процедуры и smoke-тесты.
3. Для текущего веб-демо сверяйте интерфейсы Go, OpenAPI и `database/*.sql`. Сохраняйте ACL и документы.
4. Не возвращайте RAG/векторы/модели. PostgreSQL должен сохранять предметные правила.
5. Проверяйте новую тестовую БД. Не сбрасывайте существующие данные.
6. Выполните проверки README и явно укажите, запускались ли реальные SQL и Firebase.

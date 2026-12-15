-- Дополнительное задание. Какие представления допускают создание индекса?
USE [AdventureWorksLT_Lab12_13];
GO

-- Запоминаем свойства один раз, чтобы затем вывести два отдельных списка.
DECLARE @Views TABLE (
    ViewName nvarchar(257),
    IsSchemaBound int,
    IsIndexable int,
    HasIndex bit
);

INSERT INTO @Views (ViewName, IsSchemaBound, IsIndexable, HasIndex)
SELECT SCHEMA_NAME(v.schema_id) + N'.' + v.name,
       OBJECTPROPERTY(v.object_id, 'IsSchemaBound'),
       OBJECTPROPERTY(v.object_id, 'IsIndexable'),
       OBJECTPROPERTY(v.object_id, 'IsIndexed')
FROM sys.views AS v
WHERE v.is_ms_shipped = 0;

-- 1. В нашей копии это vAllAddresses и vProductAndDescription.
-- IsIndexable говорит о допустимости индекса. HasIndex показывает, создан ли он.
SELECT ViewName, HasIndex
FROM @Views
WHERE IsIndexable = 1
ORDER BY ViewName;

-- 2. Одного SCHEMABINDING недостаточно. Смотрим и на сам запрос.
-- vGetAllCategories использует рекурсивный CTE. Можно хранить пары
-- «категория — предок» в отдельной таблице и соединять её с категориями.
-- vProductModelCatalogDescription извлекает поля из XML и не имеет SCHEMABINDING.
-- Можно хранить нужные значения в обычных столбцах и привязать VIEW к схеме.
SELECT ViewName, IsSchemaBound
FROM @Views
WHERE IsIndexable = 0
ORDER BY ViewName;

-- Неизвестный результат (например, из-за прав) выводим отдельно.
IF EXISTS (SELECT 1 FROM @Views WHERE IsIndexable IS NULL)
    SELECT ViewName AS UnknownStatus FROM @Views WHERE IsIndexable IS NULL;

-- 2.1. Сравнение двух способов чтения одних и тех же адресов. Нужен файл 1/02.sql.
USE [AdventureWorksLT_Lab12_13];
GO

-- Служебные настройки SQL Server для индексированного представления.
SET ANSI_NULLS ON;
SET ANSI_PADDING ON;
SET ANSI_WARNINGS ON;
SET ARITHABORT ON;
SET CONCAT_NULL_YIELDS_NULL ON;
SET QUOTED_IDENTIFIER ON;
SET NUMERIC_ROUNDABORT OFF;
GO

-- 1. В SSMS включи Include Actual Execution Plan и Include Live Query Statistics.
-- В сообщениях STATISTICS IO показывает, с каких объектов читались страницы.
-- EXPAND VIEWS позволяет увидеть исходный JOIN даже при повторном запуске.
SET STATISTICS IO ON;
SELECT * FROM dbo.vAllAddresses OPTION (EXPAND VIEWS);
SET STATISTICS IO OFF;
GO

-- 2. Первый индекс представления должен быть уникальным и кластерным.
-- На этом шаге SQL Server сохраняет результат JOIN и будет обновлять его сам.
IF NOT EXISTS (
    SELECT 1 FROM sys.indexes
    WHERE object_id = OBJECT_ID(N'dbo.vAllAddresses')
      AND name = N'UIX_vAllAddresses'
)
BEGIN
    -- По заданию в ключ входят все девять столбцов.
    CREATE UNIQUE CLUSTERED INDEX UIX_vAllAddresses
    ON dbo.vAllAddresses (
        CustomerID, AddressType, AddressID, AddressLine1, AddressLine2,
        City, StateProvince, CountryRegion, PostalCode
    );
END;
GO

-- 3. NOEXPAND позволяет прочитать сохранённые строки представления напрямую.
-- В плане найди UIX_vAllAddresses. Scan здесь ожидаем, так как нужны все строки.
SET STATISTICS IO ON;
SELECT * FROM dbo.vAllAddresses WITH (NOEXPAND);
SET STATISTICS IO OFF;
GO

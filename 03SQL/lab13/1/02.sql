-- 1.2. Одна строка представления описывает один адрес клиента и его назначение.
-- Повторное ALTER VIEW удаляет индексы представления. После него запусти 2/01.sql.
USE [AdventureWorksLT_Lab12_13];
GO

SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO

-- GO выделяет определение представления в отдельный пакет.
-- SCHEMABINDING защищает используемые столбцы от несовместимых изменений.
CREATE OR ALTER VIEW dbo.vAllAddresses
WITH SCHEMABINDING
AS
    SELECT ca.CustomerID,
           ca.AddressType,
           a.AddressID,
           a.AddressLine1,
           a.AddressLine2,
           a.City,
           a.StateProvince,
           a.CountryRegion,
           a.PostalCode
    FROM SalesLT.CustomerAddress AS ca
    -- В связи уже есть CustomerID и тип адреса. Улицу и город берём по AddressID.
    INNER JOIN SalesLT.Address AS a ON a.AddressID = ca.AddressID;
GO

-- Пока смотрим только первые 20 строк. Само представление содержит все адреса.
SELECT TOP (20) *
FROM dbo.vAllAddresses
ORDER BY CustomerID, AddressID;

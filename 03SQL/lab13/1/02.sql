-- 1.2. Одна строка представления описывает один адрес клиента и его назначение.
USE [AdventureWorksLT_Lab12_13];
GO

SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO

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
    INNER JOIN SalesLT.Address AS a ON a.AddressID = ca.AddressID;
GO

-- Пока смотрим только первые 20 строк. Само представление содержит все адреса.
SELECT TOP (20) *
FROM dbo.vAllAddresses
ORDER BY CustomerID, AddressID;

-- 1.4. Один товар → одна строка с двумя ценами. Поэтому функция табличная.
USE [AdventureWorksLT_Lab12_13];
GO

CREATE OR ALTER FUNCTION dbo.fn_GetMinMaxOrderPricesForProduct(@ProductID int)
RETURNS TABLE
AS
RETURN
(
    SELECT MIN(UnitPrice) AS MinUnitPrice,
           MAX(UnitPrice) AS MaxUnitPrice
    FROM SalesLT.SalesOrderDetail
    WHERE ProductID = @ProductID
);
GO

SELECT ids.ProductID, prices.MinUnitPrice, prices.MaxUnitPrice
FROM (VALUES (0), (711)) AS ids(ProductID)
CROSS APPLY dbo.fn_GetMinMaxOrderPricesForProduct(ids.ProductID) AS prices
ORDER BY ids.ProductID;

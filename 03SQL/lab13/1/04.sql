-- 1.4. Один товар → одна строка с двумя ценами. Поэтому функция табличная.
USE [AdventureWorksLT_Lab12_13];
GO

CREATE OR ALTER FUNCTION dbo.fn_GetMinMaxOrderPricesForProduct(@ProductID int)
RETURNS TABLE
AS
RETURN
(
    -- UnitPrice берём из позиций заказов. В каталоге хранится текущая ListPrice.
    SELECT MIN(UnitPrice) AS MinUnitPrice,
           MAX(UnitPrice) AS MaxUnitPrice
    FROM SalesLT.SalesOrderDetail
    WHERE ProductID = @ProductID
);
GO

-- Без GROUP BY агрегаты дают одну строку даже при отсутствии продаж.
-- Для ID 0 получим NULL в обеих колонках. Нулевая цена означала бы бесплатную продажу.
SELECT ids.ProductID, prices.MinUnitPrice, prices.MaxUnitPrice
FROM (VALUES (0), (711)) AS ids(ProductID)
CROSS APPLY dbo.fn_GetMinMaxOrderPricesForProduct(ids.ProductID) AS prices
ORDER BY ids.ProductID;

-- 1.5. Один товар → по строке на описание.
USE [AdventureWorksLT_Lab12_13];
GO

CREATE OR ALTER FUNCTION dbo.fn_GetAllDescriptionsForProduct(@ProductID int)
RETURNS TABLE
AS
RETURN
(
    SELECT d.ProductID,
           d.Name,
           prices.MinUnitPrice,
           prices.MaxUnitPrice,
           p.ListPrice,
           d.ProductModel,
           d.Culture,
           d.Description
    FROM SalesLT.vProductAndDescription AS d
    INNER JOIN SalesLT.Product AS p ON p.ProductID = d.ProductID
    CROSS APPLY dbo.fn_GetMinMaxOrderPricesForProduct(d.ProductID) AS prices
    WHERE d.ProductID = @ProductID
);
GO

SELECT descriptions.*
FROM (VALUES (0), (711)) AS ids(ProductID)
CROSS APPLY dbo.fn_GetAllDescriptionsForProduct(ids.ProductID) AS descriptions
ORDER BY descriptions.ProductID, descriptions.Culture;

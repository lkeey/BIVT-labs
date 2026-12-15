-- 1.5. Один товар → по строке на описание. Сначала выполни 1/04.sql.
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
    -- Готовое представление связывает товар, модель, язык и текст описания.
    FROM SalesLT.vProductAndDescription AS d
    INNER JOIN SalesLT.Product AS p ON p.ProductID = d.ProductID
    -- К каждому описанию добавляем две цены из функции 1.4.
    CROSS APPLY dbo.fn_GetMinMaxOrderPricesForProduct(d.ProductID) AS prices
    WHERE d.ProductID = @ProductID
);
GO

-- Для 0 нет описаний. У 711 цены повторяются, потому что меняются язык и текст.
SELECT descriptions.*
FROM (VALUES (0), (711)) AS ids(ProductID)
CROSS APPLY dbo.fn_GetAllDescriptionsForProduct(ids.ProductID) AS descriptions
ORDER BY descriptions.ProductID, descriptions.Culture;

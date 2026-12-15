USE Lab12_Triggers;
GO
SET QUOTED_IDENTIFIER ON;
GO

DROP TRIGGER IF EXISTS SalesLT.TriggerProductListPriceRules;
GO
CREATE TRIGGER SalesLT.TriggerProductListPriceRules
ON SalesLT.Product
AFTER INSERT, UPDATE
AS
BEGIN
    SET NOCOUNT ON;

    -- inserted содержит все добавленные или изменённые строки.
    IF EXISTS (
        SELECT 1
        FROM inserted AS i
        JOIN SalesLT.Product AS p
          ON p.ProductCategoryID = i.ProductCategoryID
         AND p.ProductID <> i.ProductID
        WHERE p.ListPrice > i.ListPrice * 20
    )
        THROW 50001,
              N'Вносимые изменения нарушают правило 20-кратной разницы в цене товаров из одной рубрики (слишком дешево)', 1;

    IF EXISTS (
        SELECT 1
        FROM inserted AS i
        JOIN SalesLT.Product AS p
          ON p.ProductCategoryID = i.ProductCategoryID
         AND p.ProductID <> i.ProductID
        WHERE i.ListPrice > p.ListPrice * 20
    )
        THROW 50001,
              N'Вносимые изменения нарушают правило 20-кратной разницы в цене товаров из одной рубрики (слишком дорого)', 2;
END;
GO

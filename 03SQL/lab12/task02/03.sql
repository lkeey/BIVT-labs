USE Lab12_Triggers;
GO
SET QUOTED_IDENTIFIER ON;
GO

-- WITH CHECK проверяет данные и возвращает внешнему ключу доверенный статус.
ALTER TABLE SalesLT.Product
WITH CHECK CHECK CONSTRAINT FK_Product_ProductCategory_ProductCategoryID;
GO
DISABLE TRIGGER SalesLT.TriggerProduct ON SalesLT.Product;
DISABLE TRIGGER SalesLT.TriggerProductCategory ON SalesLT.ProductCategory;
GO

-- Повторяем два опыта: теперь ошибки должен выдать внешний ключ.
BEGIN TRANSACTION;
BEGIN TRY
    INSERT INTO SalesLT.Product
        (Name, ProductNumber, StandardCost, ListPrice, ProductCategoryID, SellStartDate)
    VALUES (N'Lab12 invalid category', N'LAB12-BAD-CATEGORY', 100,
            200, -1, GETDATE());
    PRINT N'ОШИБКА ТЕСТА: товар добавился';
END TRY
BEGIN CATCH
    PRINT N'Ошибка добавления товара: ' + ERROR_MESSAGE();
END CATCH;
IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;

BEGIN TRANSACTION;
BEGIN TRY
    DELETE FROM SalesLT.ProductCategory
    WHERE ProductCategoryID = 5;
    PRINT N'ОШИБКА ТЕСТА: категория удалилась';
END TRY
BEGIN CATCH
    PRINT N'Ошибка удаления категории: ' + ERROR_MESSAGE();
END CATCH;
IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;

SELECT name, is_disabled, is_not_trusted
FROM sys.foreign_keys
WHERE name = N'FK_Product_ProductCategory_ProductCategoryID';

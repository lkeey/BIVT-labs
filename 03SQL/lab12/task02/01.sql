USE Lab12_Triggers;
GO
SET QUOTED_IDENTIFIER ON; -- жаловался sql на ""
GO

DROP TRIGGER IF EXISTS SalesLT.TriggerProduct;
GO
CREATE TRIGGER SalesLT.TriggerProduct
ON SalesLT.Product
AFTER INSERT, UPDATE
AS
BEGIN
    SET NOCOUNT ON; -- скрывает служебные сообщения вида (1 row affected)

    -- У каждого товара с заданной категорией она должна существовать.
    IF EXISTS (
        SELECT 1
        FROM inserted AS i
        LEFT JOIN SalesLT.ProductCategory AS c
          ON c.ProductCategoryID = i.ProductCategoryID
        WHERE i.ProductCategoryID IS NOT NULL
          AND c.ProductCategoryID IS NULL
    )
        THROW 50002,
              N'Ошибка: попытка нарушения ссылочной целостности между таблицами Product и ProductCategory, транзакция отменена', 0;
END;
GO

DROP TRIGGER IF EXISTS SalesLT.TriggerProductCategory;
GO
CREATE TRIGGER SalesLT.TriggerProductCategory
ON SalesLT.ProductCategory
AFTER DELETE, UPDATE
AS
BEGIN
    SET NOCOUNT ON; 

    -- deleted содержит удалённые категории и старые версии изменённых.
    IF EXISTS (
        SELECT 1
        FROM deleted AS d
        JOIN SalesLT.Product AS p
          ON p.ProductCategoryID = d.ProductCategoryID
        WHERE NOT EXISTS (
            SELECT 1
            FROM inserted AS i
            WHERE i.ProductCategoryID = d.ProductCategoryID
        )
    )
        THROW 50002,
              N'Ошибка: попытка нарушения ссылочной целостности между таблицами Product и ProductCategory, транзакция отменена', 1;
END;
GO

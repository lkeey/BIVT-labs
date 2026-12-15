DECLARE @MinPrice money, @MaxPrice money;
SELECT @MinPrice = MIN(ListPrice), @MaxPrice = MAX(ListPrice)
FROM SalesLT.Product
WHERE ProductCategoryID = 5;

PRINT N'Минимальная цена: ' + CAST(@MinPrice AS nvarchar(20))
    + N', максимальная цена: ' + CAST(@MaxPrice AS nvarchar(20));

-- Транзакция гарантирует, что тестовый товар не останется в базе.
BEGIN TRANSACTION;
BEGIN TRY
    INSERT INTO SalesLT.Product
        (Name, ProductNumber, StandardCost, ListPrice, ProductCategoryID, SellStartDate)
    VALUES (N'Lab12 expensive bike', N'LAB12-PRICE-HIGH', 100,
            @MaxPrice * 21, 5, GETDATE());
    PRINT N'ОШИБКА ТЕСТА: дорогой товар добавился';
END TRY
BEGIN CATCH
    PRINT N'Ошибка дорогого товара: ' + ERROR_MESSAGE();
END CATCH;
IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;

BEGIN TRANSACTION; 
BEGIN TRY
    INSERT INTO SalesLT.Product
        (Name, ProductNumber, StandardCost, ListPrice, ProductCategoryID, SellStartDate)
    VALUES (N'Lab12 cheap bike', N'LAB12-PRICE-LOW', 1,
            @MinPrice / 21, 5, GETDATE());
    PRINT N'ОШИБКА ТЕСТА: дешёвый товар добавился';
END TRY
BEGIN CATCH
    PRINT N'Ошибка дешёвого товара: ' + ERROR_MESSAGE();
END CATCH;
IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;

DECLARE @SalesOrderID int = 1;

BEGIN TRY
    IF NOT EXISTS (
        SELECT 1
        FROM SalesLT.SalesOrderHeader
        WHERE SalesOrderID = @SalesOrderID
    )
    BEGIN
        DECLARE @Message nvarchar(2048) =
            CONCAT(N'Заказ #', @SalesOrderID, N' не существует');

        THROW 50001, @Message, 1;
    END;

    DELETE FROM SalesLT.SalesOrderDetail
    WHERE SalesOrderID = @SalesOrderID;

    DELETE FROM SalesLT.SalesOrderHeader
    WHERE SalesOrderID = @SalesOrderID;
END TRY
BEGIN CATCH
    PRINT ERROR_MESSAGE();
END CATCH;
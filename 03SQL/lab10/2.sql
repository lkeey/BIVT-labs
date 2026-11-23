-- DECLARE @SalesOrderID int = 71949;
DECLARE @SalesOrderID int = 0;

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

    BEGIN TRANSACTION;

    DELETE FROM SalesLT.SalesOrderDetail
    WHERE SalesOrderID = @SalesOrderID;

    -- Только для проверки отката:
    RAISERROR (N'Это сообщение %s %d.', -- Текст сообщения.
           25, -- Код серьезности (Severity),
           1, -- Код состояния (State),
           N'номер', -- Первый аргумент.
           5); 

    DELETE FROM SalesLT.SalesOrderHeader
    WHERE SalesOrderID = @SalesOrderID;

    COMMIT TRANSACTION;
END TRY
BEGIN CATCH
    IF @@TRANCOUNT > 0
    BEGIN
        ROLLBACK TRANSACTION;
        THROW;
    END
    ELSE
        PRINT ERROR_MESSAGE();
END CATCH;
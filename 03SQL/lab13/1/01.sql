-- 1.1. Один клиент → одно число. Каждый заказ учитываем один раз по его заголовку.
USE [AdventureWorksLT_Lab12_13];
GO

CREATE OR ALTER FUNCTION dbo.fn_GetOrdersTotalDueForCustomer(@CustomerID int)
RETURNS money
AS
BEGIN
    DECLARE @TotalDue money;

    -- Без заказов SUM даёт NULL. В этой работе считаем, что клиент потратил 0.
    SELECT @TotalDue = COALESCE(SUM(TotalDue), 0)
    FROM SalesLT.SalesOrderHeader
    WHERE CustomerID = @CustomerID;

    RETURN @TotalDue;
END;
GO

-- Скалярную функцию можно поставить в SELECT как обычное выражение.
-- VALUES создаёт две строки с одним столбцом CustomerID.
SELECT ids.CustomerID,
       dbo.fn_GetOrdersTotalDueForCustomer(ids.CustomerID) AS TotalDue
FROM (VALUES (1), (30113)) AS ids(CustomerID)
ORDER BY ids.CustomerID;

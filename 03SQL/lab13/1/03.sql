-- 1.3. Один клиент → все его адреса. Сначала выполни 1/02.sql.
USE [AdventureWorksLT_Lab12_13];
GO

-- RETURNS TABLE означает, что результат можно использовать в FROM.
-- Столбцы уже заданы в представлении, здесь нужен только фильтр.
CREATE OR ALTER FUNCTION dbo.fn_GetAddressesForCustomer(@CustomerID int)
RETURNS TABLE
AS
RETURN
(
    SELECT *
    FROM dbo.vAllAddresses
    WHERE CustomerID = @CustomerID
);
GO

-- Для одного клиента достаточно SELECT * FROM dbo.fn_GetAddressesForCustomer(29503).
-- Для трёх клиентов CROSS APPLY передаёт каждый ID в функцию и собирает один результат.
-- Если адресов нет (ID 0), строк для этого клиента в результате нет.
SELECT addresses.*
FROM (VALUES (0), (29502), (29503)) AS ids(CustomerID)
CROSS APPLY dbo.fn_GetAddressesForCustomer(ids.CustomerID) AS addresses
ORDER BY addresses.CustomerID, addresses.AddressID;

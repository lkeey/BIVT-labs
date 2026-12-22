-- 1.3. Один клиент → все его адреса.
USE [AdventureWorksLT_Lab12_13];
GO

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

CREATE OR ALTER FUNCTION dbo.fn_GetAddressesForCustomer_2(@CustomerID int)
RETURNS @Addresses TABLE (CustomerID int, AddressID int)
AS
BEGIN
    INSERT INTO @Addresses
    SELECT *
    FROM dbo.vAllAddresses
    WHERE CustomerID = @CustomerID;

    RETURN;
END;
;
GO

SELECT addresses.*
FROM (VALUES (0), (29502), (29503)) AS ids(CustomerID)
CROSS APPLY dbo.fn_GetAddressesForCustomer(ids.CustomerID) AS addresses
ORDER BY addresses.CustomerID, addresses.AddressID;

SELECT addresses.*
FROM (VALUES (0), (29502), (29503)) AS ids(CustomerID)
CROSS APPLY dbo.fn_GetAddressesForCustomer_2(ids.CustomerID) AS addresses
ORDER BY addresses.CustomerID, addresses.AddressID;

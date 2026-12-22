USE [AdventureWorksLT_Lab12_13];
GO


CREATE OR ALTER FUNCTION dbo.fn_GetAddressesForCustomer(ProductID int)
RETURNS TABLE
AS
RETURN
(
    SELECT *
    FROM SalesLT.SalesOrderDetail as product
    WHERE product = @ProductID
);
GO
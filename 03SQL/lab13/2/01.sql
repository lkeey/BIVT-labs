USE [AdventureWorksLT_Lab12_13];
GO

SET ANSI_NULLS ON;
SET ANSI_PADDING ON;
SET ANSI_WARNINGS ON;
SET ARITHABORT ON;
SET CONCAT_NULL_YIELDS_NULL ON;
SET QUOTED_IDENTIFIER ON;
SET NUMERIC_ROUNDABORT OFF;
GO

DROP INDEX IF EXISTS UIX_vAllAddresses ON dbo.vAllAddresses;
GO

SELECT * FROM dbo.vAllAddresses;
GO

CREATE UNIQUE CLUSTERED INDEX UIX_vAllAddresses
ON dbo.vAllAddresses (
    CustomerID, AddressType, AddressID, AddressLine1, AddressLine2,
    City, StateProvince, CountryRegion, PostalCode
);
GO

SELECT * FROM dbo.vAllAddresses WITH (NOEXPAND);
GO

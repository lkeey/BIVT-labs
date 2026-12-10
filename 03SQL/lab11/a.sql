
DECLARE @product nvarchar(max);

DECLARE ProductNames CURSOR LOCAL FAST_FORWARD FOR
SELECT Name
FROM SalesLT.Product

OPEN ProductNames;
FETCH NEXT FROM ProductNames INTO @product;

WHILE @@FETCH_STATUS = 0
BEGIN
    PRINT CONCAT(N'продукт:', @product)
    
    FETCH NEXT FROM ProductNames INTO @product;
END;
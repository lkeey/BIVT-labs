DECLARE @StringToFind nvarchar(2000) = N'Bike';
DECLARE @SchemaName sysname;
DECLARE @TableName sysname;
DECLARE @Rows int;
DECLARE @FetchStatus int;

DECLARE AllTables CURSOR LOCAL FAST_FORWARD FOR
SELECT TABLE_SCHEMA, TABLE_NAME
FROM INFORMATION_SCHEMA.TABLES
WHERE TABLE_TYPE = N'BASE TABLE'
ORDER BY TABLE_SCHEMA, TABLE_NAME;

OPEN AllTables;
FETCH NEXT FROM AllTables INTO @SchemaName, @TableName;
SET @FetchStatus = @@FETCH_STATUS;

WHILE @FetchStatus = 0
BEGIN
    BEGIN TRY
        SET @Rows = 0;
        EXEC @Rows = SalesLT.uspFindStringInTable
            @schema = @SchemaName,
            @table = @TableName,
            @stringToFind = @StringToFind;

        IF @Rows = 0
            PRINT CONCAT(N'В таблице ', @SchemaName, N'.', @TableName,
                N' не найдено строк совпадений');
        ELSE
            PRINT CONCAT(N'В таблице ', @SchemaName, N'.', @TableName,
                N' найдено строк: ', @Rows);
    END TRY
    BEGIN CATCH
        PRINT CONCAT(N'Ошибка в таблице ', @SchemaName, N'.', @TableName,
            N': ', ERROR_MESSAGE());
    END CATCH;

    FETCH NEXT FROM AllTables INTO @SchemaName, @TableName;
    SET @FetchStatus = @@FETCH_STATUS;
END;

CLOSE AllTables;
DEALLOCATE AllTables;

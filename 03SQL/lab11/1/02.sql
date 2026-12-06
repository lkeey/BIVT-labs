DECLARE @SchemaName sysname = N'SalesLT';
DECLARE @TableName sysname = N'Product';
DECLARE @StringToFind nvarchar(2000) = N'Bike';

DECLARE @ColumnName sysname;
DECLARE @WhereClause nvarchar(max) = N'';
DECLARE @Sql nvarchar(max);

DECLARE TextColumns CURSOR LOCAL FAST_FORWARD FOR
SELECT COLUMN_NAME
FROM INFORMATION_SCHEMA.COLUMNS
WHERE TABLE_SCHEMA = @SchemaName
  AND TABLE_NAME = @TableName
  AND DATA_TYPE IN (N'char', N'nchar', N'varchar', N'nvarchar', N'text', N'ntext')
ORDER BY ORDINAL_POSITION;

OPEN TextColumns;
FETCH NEXT FROM TextColumns INTO @ColumnName;

WHILE @@FETCH_STATUS = 0
BEGIN
    IF @WhereClause <> N''
        SET @WhereClause += N' OR ';

    SET @WhereClause += N'CHARINDEX(@SearchText, CONVERT(nvarchar(max), '
        + QUOTENAME(@ColumnName) + N')) > 0';

    FETCH NEXT FROM TextColumns INTO @ColumnName;
END;

CLOSE TextColumns;
DEALLOCATE TextColumns;

IF @WhereClause = N''
BEGIN
    PRINT N'Указанная таблица не найдена или не содержит текстовых столбцов.';
END
ELSE
BEGIN
    SET @Sql = N'SELECT * FROM '
        + QUOTENAME(@SchemaName) + N'.' + QUOTENAME(@TableName)
        + N' WHERE ' + @WhereClause + N';';

    PRINT @Sql;
    EXEC sys.sp_executesql @Sql,
        N'@SearchText nvarchar(2000)',
        @SearchText = @StringToFind;
END;

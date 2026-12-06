CREATE OR ALTER PROCEDURE SalesLT.uspFindStringInTable
    @schema sysname,
    @table sysname,
    @stringToFind nvarchar(2000)
AS
BEGIN
    SET NOCOUNT ON;

    IF OBJECT_ID(QUOTENAME(@schema) + N'.' + QUOTENAME(@table), N'U') IS NULL
        THROW 50001, N'Таблица не найдена или недоступна.', 1;

    DECLARE @ColumnName sysname;
    DECLARE @WhereClause nvarchar(max) = N'';
    DECLARE @Sql nvarchar(max);
    DECLARE @Rows int = 0;

    DECLARE TextColumns CURSOR LOCAL FAST_FORWARD FOR
    SELECT COLUMN_NAME
    FROM INFORMATION_SCHEMA.COLUMNS
    WHERE TABLE_SCHEMA = @schema
      AND TABLE_NAME = @table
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

    IF @WhereClause <> N''
    BEGIN
        SET @Sql = N'SELECT * FROM '
            + QUOTENAME(@schema) + N'.' + QUOTENAME(@table)
            + N' WHERE ' + @WhereClause + N';'
            + N' SET @MatchCount = @@ROWCOUNT;';

        EXEC sys.sp_executesql @Sql,
            N'@SearchText nvarchar(2000), @MatchCount int OUTPUT',
            @SearchText = @stringToFind,
            @MatchCount = @Rows OUTPUT;
    END;

    RETURN @Rows;
END;
GO

-- Проверка на данных задачи 1.2.
DECLARE @Found int;
EXEC @Found = SalesLT.uspFindStringInTable
    @schema = N'SalesLT',
    @table = N'Product',
    @stringToFind = N'Bike';
PRINT CONCAT(N'Найдено строк: ', @Found);
GO

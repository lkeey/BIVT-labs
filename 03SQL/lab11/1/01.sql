DECLARE @SchemaName sysname = N'SalesLT';
DECLARE @TableName sysname = N'Product';

SELECT
    COLUMN_NAME AS ColumnName,
    DATA_TYPE AS [Type]
FROM INFORMATION_SCHEMA.COLUMNS
WHERE TABLE_SCHEMA = @SchemaName
  AND TABLE_NAME = @TableName
  AND DATA_TYPE IN (N'char', N'nchar', N'varchar', N'nvarchar', N'text', N'ntext')
ORDER BY ORDINAL_POSITION;


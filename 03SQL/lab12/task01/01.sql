USE Lab12_Triggers;
GO

DECLARE @Count int;

-- Товар нарушает правило, если он дороже минимальной цены категории более чем в 20 раз.
SELECT p.*
FROM SalesLT.Product AS p
WHERE p.ProductCategoryID IS NOT NULL
  AND p.ListPrice > 20 * (
      SELECT MIN(other_product.ListPrice)
      FROM SalesLT.Product AS other_product
      WHERE other_product.ProductCategoryID = p.ProductCategoryID
  );

-- @@ROWCOUNT хранит число строк, которые вернул предыдущий SELECT.
SET @Count = @@ROWCOUNT;

IF @Count > 0
    PRINT N'Правило 20-кратной разницы в цене нарушено у '
          + CAST(@Count AS nvarchar(10)) + N' товаров';
ELSE
    PRINT N'Правило 20-кратной разницы в цене соблюдено';

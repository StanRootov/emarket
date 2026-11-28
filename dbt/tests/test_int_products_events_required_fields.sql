SELECT *
FROM {{ ref('int_products_events') }}
WHERE cdc_operation IN ('r', 'c', 'u')
  AND (
      product_id IS NULL
      OR category_id IS NULL
      OR product_code IS NULL
      OR internal_barcode IS NULL
      OR title IS NULL
      OR units_per_package IS NULL
      OR is_markdown IS NULL
      OR vat_rate IS NULL
      OR is_active IS NULL
      OR created_at IS NULL
      OR updated_at IS NULL
  )

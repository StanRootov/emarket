SELECT *
FROM {{ ref('int_products_current') }}
WHERE btrim(product_code) = ''
   OR btrim(internal_barcode) = ''
   OR btrim(title) = ''
   OR units_per_package <= 0
   OR vat_rate NOT IN (0, 10, 22)
   OR (is_markdown AND source_product_id IS NULL)
   OR (NOT is_markdown AND source_product_id IS NOT NULL)
   OR source_product_id = product_id

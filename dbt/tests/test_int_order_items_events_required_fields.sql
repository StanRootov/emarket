SELECT
    order_id,
    line_number,
    product_id,
    quantity,
    unit_price,
    vat_rate
FROM {{ ref('int_order_items_events') }}
WHERE cdc_operation IN ('r', 'c', 'u')
AND (
    order_id IS NULL
    OR line_number IS NULL
    OR product_id IS NULL
    OR quantity IS NULL
    OR unit_price IS NULL
    OR vat_rate IS NULL
)

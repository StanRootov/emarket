SELECT
    order_id,
    line_number,
    quantity,
    unit_price,
    vat_rate
FROM {{ ref('int_order_items_current') }}
WHERE cdc_operation IN ('r', 'c', 'u')
AND (
    line_number < 0
    OR quantity < 0
    OR unit_price <= 0
    OR vat_rate NOT IN (0, 10, 22)
)

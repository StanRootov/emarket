SELECT
    order_id,
    line_number
FROM {{ ref('mart_order_items') }}
WHERE gmv_completed IS DISTINCT FROM (
        CASE WHEN status_code = 'completed' THEN line_amount ELSE 0 END
    )
   OR units_sold IS DISTINCT FROM (
        CASE WHEN status_code = 'completed' THEN quantity ELSE 0 END
    )
   OR quantity <= 0
   OR unit_price < 0
   OR line_amount IS DISTINCT FROM quantity * unit_price

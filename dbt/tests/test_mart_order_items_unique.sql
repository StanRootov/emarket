SELECT
    order_id,
    line_number
FROM {{ ref('mart_order_items') }}
GROUP BY order_id, line_number
HAVING COUNT(*) > 1

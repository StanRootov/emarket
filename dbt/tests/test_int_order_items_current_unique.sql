SELECT
    order_id,
    line_number,
    COUNT(*) AS cnt
FROM {{ ref('int_order_items_current') }}
GROUP BY order_id, line_number
HAVING COUNT(*) > 1

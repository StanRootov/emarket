SELECT
    order_id,
    COUNT(*) AS duplicate_count
FROM {{ ref('int_orders_current') }}
GROUP BY order_id
HAVING COUNT(*) > 1

SELECT order_id, line_number
FROM {{ ref('fct_order_item') }}
GROUP BY order_id, line_number
HAVING COUNT(*) > 1

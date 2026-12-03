SELECT COALESCE(o.order_id, m.order_id) AS order_id
FROM {{ ref('fct_order') }} AS o
FULL JOIN {{ ref('mart_orders') }} AS m
    ON o.order_id = m.order_id
WHERE o.order_id IS NULL
   OR m.order_id IS NULL
   OR m.order_amount IS DISTINCT FROM o.order_amount
   OR m.order_count IS DISTINCT FROM o.order_count
   OR m.line_count IS DISTINCT FROM o.line_count
   OR m.item_quantity IS DISTINCT FROM o.item_quantity

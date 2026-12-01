WITH items_agg AS (
    SELECT
        order_id,
        COUNT(*) AS line_count,
        SUM(quantity) AS item_quantity,
        SUM(line_amount) AS order_amount
    FROM {{ ref('fct_order_item') }}
    GROUP BY order_id
)
SELECT COALESCE(o.order_id, i.order_id) AS order_id
FROM {{ ref('fct_order') }} AS o
FULL JOIN items_agg AS i
    ON i.order_id = o.order_id
WHERE o.order_id IS NULL
   OR o.line_count IS DISTINCT FROM COALESCE(i.line_count, 0)
   OR o.item_quantity IS DISTINCT FROM COALESCE(i.item_quantity, 0)
   OR o.order_amount IS DISTINCT FROM COALESCE(i.order_amount, 0)

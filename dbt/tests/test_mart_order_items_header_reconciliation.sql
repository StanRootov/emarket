WITH items_agg AS (
    SELECT
        order_id,
        COUNT(*) AS line_count,
        SUM(quantity) AS item_quantity,
        SUM(line_amount) AS order_amount,
        SUM(gmv_completed) AS gmv_completed,
        SUM(units_sold) AS units_sold
    FROM {{ ref('mart_order_items') }}
    GROUP BY order_id
)
SELECT COALESCE(o.order_id, i.order_id) AS order_id
FROM {{ ref('mart_orders') }} AS o
FULL JOIN items_agg AS i
    ON i.order_id = o.order_id
WHERE o.order_id IS NULL
   OR i.order_id IS NULL
   OR i.line_count IS DISTINCT FROM o.line_count
   OR i.item_quantity IS DISTINCT FROM o.item_quantity
   OR i.order_amount IS DISTINCT FROM o.order_amount
   OR i.gmv_completed IS DISTINCT FROM o.gmv_completed
   OR i.units_sold IS DISTINCT FROM (
        CASE WHEN o.status_code = 'completed' THEN o.item_quantity ELSE 0 END
    )

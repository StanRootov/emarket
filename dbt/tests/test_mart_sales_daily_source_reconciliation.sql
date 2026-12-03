WITH expected AS (
    SELECT
        order_date_key,
        city_id,
        SUM(order_count) AS order_count,
        SUM(completed_order_count) AS completed_order_count,
        SUM(cancelled_order_count) AS cancelled_order_count,
        SUM(open_order_count) AS open_order_count,
        SUM(order_amount) AS order_amount,
        SUM(gmv_completed) AS gmv_completed,
        SUM(CASE WHEN status_code = 'completed' THEN item_quantity ELSE 0 END) AS units_sold
    FROM {{ ref('mart_orders') }}
    GROUP BY order_date_key, city_id
)
SELECT
    COALESCE(e.order_date_key, m.order_date_key) AS order_date_key,
    COALESCE(e.city_id, m.city_id) AS city_id
FROM expected AS e
FULL JOIN {{ ref('mart_sales_daily') }} AS m
    ON m.order_date_key = e.order_date_key
    AND m.city_id = e.city_id
WHERE e.order_date_key IS NULL
   OR m.order_date_key IS NULL
   OR e.order_count IS DISTINCT FROM m.order_count
   OR e.completed_order_count IS DISTINCT FROM m.completed_order_count
   OR e.cancelled_order_count IS DISTINCT FROM m.cancelled_order_count
   OR e.open_order_count IS DISTINCT FROM m.open_order_count
   OR e.order_amount IS DISTINCT FROM m.order_amount
   OR e.gmv_completed IS DISTINCT FROM m.gmv_completed
   OR e.units_sold IS DISTINCT FROM m.units_sold

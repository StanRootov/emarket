SELECT
    order_date_key,
    city_id
FROM {{ ref('mart_sales_daily') }}
GROUP BY order_date_key, city_id
HAVING COUNT(*) > 1

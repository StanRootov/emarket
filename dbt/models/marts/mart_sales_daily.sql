{{ config(distributed_by='order_date_key') }}

SELECT
    order_date_key,
    order_date,
    month_start_date,
    city_id,
    city_name,
    region_name,
    latitude,
    longitude,
    seasonal_period,
    SUM(order_count) AS order_count,
    SUM(completed_order_count) AS completed_order_count,
    SUM(cancelled_order_count) AS cancelled_order_count,
    SUM(open_order_count) AS open_order_count,
    SUM(order_amount) AS order_amount,
    SUM(gmv_completed) AS gmv_completed,
    SUM(CASE WHEN status_code = 'completed' THEN item_quantity ELSE 0 END) AS units_sold
FROM {{ ref('mart_orders') }}
GROUP BY
    order_date_key,
    order_date,
    month_start_date,
    city_id,
    city_name,
    region_name,
    latitude,
    longitude,
    seasonal_period

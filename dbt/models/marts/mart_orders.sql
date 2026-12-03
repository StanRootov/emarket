{{ config(distributed_by='order_id') }}

SELECT
    o.order_id,
    o.order_number,
    o.customer_id,
    c.gender,
    c.registered_at,
    os.status_code,
    os.status_name,
    os.is_final,
    o.delivery_type_id,
    dt.delivery_type_name,
    o.payment_type_id,
    pt.payment_type_name,
    o.city_id,
    ci.city_name,
    ci.region_name,
    ci.latitude,
    ci.longitude,
    ci.timezone,
    o.order_date_key,
    d.full_date AS order_date,
    d.month_start_date,
    d.year,
    d.month,
    o.order_amount,
    o.order_count,
    o.line_count,
    o.item_quantity,
    o.payment_duration_sec,
    o.completion_duration_sec,
    o.cancellation_duration_sec,
    o.created_at,
    o.paid_at,
    o.completed_at,
    o.cancelled_at,
    o.created_at AT TIME ZONE ci.timezone AS local_created_at,
    (EXTRACT(HOUR FROM o.created_at AT TIME ZONE ci.timezone))::smallint AS local_hour,
    (EXTRACT(ISODOW FROM o.created_at AT TIME ZONE ci.timezone))::smallint AS local_day_of_week,
    (CASE WHEN os.status_code = 'completed' THEN o.order_amount ELSE 0 END) AS gmv_completed,
    (CASE WHEN os.status_code = 'completed' THEN 1 ELSE 0 END) AS completed_order_count,
    (CASE WHEN os.status_code = 'cancelled' THEN 1 ELSE 0 END) AS cancelled_order_count,
    (CASE WHEN NOT os.is_final THEN 1 ELSE 0 END) AS open_order_count,
    CASE
        WHEN d.month = 11 AND d.day_of_month BETWEEN 26 AND 30
            THEN 'black_friday'
        WHEN d.month = 12
            THEN 'new_year'
        WHEN d.month = 3 AND d.day_of_month BETWEEN 5 AND 8
            THEN 'march_8'
        WHEN d.month IN (8, 9)
            THEN 'back_to_school'
        ELSE 'regular'
    END AS seasonal_period
FROM {{ ref('fct_order') }} AS o
LEFT JOIN {{ ref('dim_customer') }} AS c
    ON o.customer_id = c.customer_id
LEFT JOIN {{ ref('dim_order_status') }} AS os
    ON o.current_status_key = os.status_key
LEFT JOIN {{ ref('dim_delivery_type') }} AS dt
    ON o.delivery_type_id = dt.delivery_type_id
LEFT JOIN {{ ref('dim_payment_type') }} AS pt
    ON o.payment_type_id = pt.payment_type_id
LEFT JOIN {{ ref('dim_city') }} AS ci
    ON o.city_id = ci.city_id
LEFT JOIN {{ ref('dim_date') }} AS d
    ON o.order_date_key = d.date_key

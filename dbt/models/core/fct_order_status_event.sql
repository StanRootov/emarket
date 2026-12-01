SELECT
    h.order_status_history_id,
    h.order_id,
    o.order_number,
    o.customer_id,
    o.city_id,
    o.payment_type_id,
    o.delivery_type_id,
    TO_CHAR(o.created_at AT TIME ZONE 'Europe/Moscow', 'YYYYMMDD')::integer AS order_date_key,
    TO_CHAR(h.created_at AT TIME ZONE 'Europe/Moscow', 'YYYYMMDD')::integer AS status_date_key,
    prev.status_key AS previous_status_key,
    curr.status_key AS current_status_key,
    h.created_at AS status_changed_at,
    1 AS event_count
FROM {{ ref('int_order_status_history_current') }} AS h
LEFT JOIN {{ ref('int_orders_current') }} AS o
    ON o.order_id = h.order_id
LEFT JOIN {{ ref('dim_order_status') }} AS prev
    ON prev.status_code = h.previous_status
LEFT JOIN {{ ref('dim_order_status') }} AS curr
    ON curr.status_code = h.current_status

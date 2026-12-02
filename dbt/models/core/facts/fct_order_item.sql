SELECT
    i.order_id,
    i.line_number,
    o.order_number,
    i.product_id,
    o.customer_id,
    o.city_id,
    o.payment_type_id,
    o.delivery_type_id,
    ds.status_key AS current_status_key,
    TO_CHAR(o.created_at AT TIME ZONE 'Europe/Moscow', 'YYYYMMDD')::integer AS order_date_key,
    i.quantity,
    i.unit_price,
    i.vat_rate,
    (i.quantity * i.unit_price)::numeric(20, 2) AS line_amount
FROM {{ ref('int_order_items_current') }} AS i
LEFT JOIN {{ ref('int_orders_current') }} AS o
    ON o.order_id = i.order_id
LEFT JOIN {{ ref('dim_order_status') }} AS ds
    ON ds.status_code = o.status

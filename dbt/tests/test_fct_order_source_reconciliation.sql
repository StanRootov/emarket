SELECT COALESCE(o.order_id, f.order_id) AS order_id
FROM {{ ref('int_orders_current') }} AS o
FULL JOIN {{ ref('fct_order') }} AS f
    ON f.order_id = o.order_id
LEFT JOIN {{ ref('dim_order_status') }} AS ds
    ON ds.status_code = o.status
WHERE o.order_id IS NULL
   OR f.order_id IS NULL
   OR f.order_number IS DISTINCT FROM o.order_number
   OR f.customer_id IS DISTINCT FROM o.customer_id
   OR f.city_id IS DISTINCT FROM o.city_id
   OR f.payment_type_id IS DISTINCT FROM o.payment_type_id
   OR f.delivery_type_id IS DISTINCT FROM o.delivery_type_id
   OR f.current_status_key IS DISTINCT FROM ds.status_key
   OR f.created_at IS DISTINCT FROM o.created_at
   OR f.updated_at IS DISTINCT FROM o.updated_at
   OR f.order_date_key IS DISTINCT FROM
       TO_CHAR(o.created_at AT TIME ZONE 'Europe/Moscow', 'YYYYMMDD')::integer
   OR f.order_count IS DISTINCT FROM 1

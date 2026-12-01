SELECT e.order_status_history_id
FROM {{ ref('fct_order_status_event') }} AS e
LEFT JOIN {{ ref('fct_order') }} AS o
    ON o.order_id = e.order_id
WHERE o.order_id IS NULL
   OR e.order_number IS DISTINCT FROM o.order_number
   OR e.customer_id IS DISTINCT FROM o.customer_id
   OR e.city_id IS DISTINCT FROM o.city_id
   OR e.payment_type_id IS DISTINCT FROM o.payment_type_id
   OR e.delivery_type_id IS DISTINCT FROM o.delivery_type_id
   OR e.order_date_key IS DISTINCT FROM o.order_date_key

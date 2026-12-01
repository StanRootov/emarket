SELECT i.order_id, i.line_number
FROM {{ ref('fct_order_item') }} AS i
LEFT JOIN {{ ref('fct_order') }} AS o
    ON o.order_id = i.order_id
WHERE o.order_id IS NULL
   OR i.order_number IS DISTINCT FROM o.order_number
   OR i.customer_id IS DISTINCT FROM o.customer_id
   OR i.city_id IS DISTINCT FROM o.city_id
   OR i.payment_type_id IS DISTINCT FROM o.payment_type_id
   OR i.delivery_type_id IS DISTINCT FROM o.delivery_type_id
   OR i.order_date_key IS DISTINCT FROM o.order_date_key
   OR i.current_status_key IS DISTINCT FROM o.current_status_key

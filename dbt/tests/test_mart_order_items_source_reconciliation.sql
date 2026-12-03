SELECT
    COALESCE(i.order_id, m.order_id) AS order_id,
    COALESCE(i.line_number, m.line_number) AS line_number
FROM {{ ref('fct_order_item') }} AS i
FULL JOIN {{ ref('mart_order_items') }} AS m
    ON m.order_id = i.order_id
    AND m.line_number = i.line_number
WHERE i.order_id IS NULL
   OR m.order_id IS NULL
   OR m.product_id IS DISTINCT FROM i.product_id
   OR m.order_number IS DISTINCT FROM i.order_number
   OR m.customer_id IS DISTINCT FROM i.customer_id
   OR m.city_id IS DISTINCT FROM i.city_id
   OR m.payment_type_id IS DISTINCT FROM i.payment_type_id
   OR m.delivery_type_id IS DISTINCT FROM i.delivery_type_id
   OR m.order_date_key IS DISTINCT FROM i.order_date_key
   OR m.quantity IS DISTINCT FROM i.quantity
   OR m.unit_price IS DISTINCT FROM i.unit_price
   OR m.vat_rate IS DISTINCT FROM i.vat_rate
   OR m.line_amount IS DISTINCT FROM i.line_amount

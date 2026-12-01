SELECT
    COALESCE(i.order_id, f.order_id) AS order_id,
    COALESCE(i.line_number, f.line_number) AS line_number
FROM {{ ref('int_order_items_current') }} AS i
FULL JOIN {{ ref('fct_order_item') }} AS f
    ON f.order_id = i.order_id
   AND f.line_number = i.line_number
WHERE i.order_id IS NULL
   OR f.order_id IS NULL
   OR f.product_id IS DISTINCT FROM i.product_id
   OR f.quantity IS DISTINCT FROM i.quantity
   OR f.unit_price IS DISTINCT FROM i.unit_price
   OR f.vat_rate IS DISTINCT FROM i.vat_rate
   OR f.line_amount IS DISTINCT FROM (i.quantity * i.unit_price)::numeric(20, 2)

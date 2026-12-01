SELECT order_id, line_number
FROM {{ ref('fct_order_item') }}
WHERE line_number <= 0
   OR quantity <= 0
   OR unit_price < 0
   OR vat_rate NOT IN (0, 10, 22)
   OR line_amount < 0

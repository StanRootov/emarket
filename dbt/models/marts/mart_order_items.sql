{{ config(distributed_by='order_id') }}

SELECT
    i.order_id,
    i.line_number,
    o.order_number,
    o.customer_id,
    o.status_code,
    o.status_name,
    o.city_id,
    o.city_name,
    o.region_name,
    o.latitude,
    o.longitude,
    o.timezone,
    o.payment_type_id,
    o.payment_type_name,
    o.delivery_type_id,
    o.delivery_type_name,
    o.order_date_key,
    o.order_date,
    o.month_start_date,
    o.year,
    o.month,
    o.seasonal_period,
    i.product_id,
    p.product_code,
    p.title AS product_name,
    p.brand_name,
    p.category_id,
    p.category_name,
    p.root_category_id,
    p.root_category_name,
    p.is_markdown,
    i.quantity,
    i.unit_price,
    i.vat_rate,
    i.line_amount,
    CASE WHEN o.status_code = 'completed' THEN i.line_amount ELSE 0 END AS gmv_completed,
    CASE WHEN o.status_code = 'completed' THEN i.quantity ELSE 0 END AS units_sold
FROM {{ ref('fct_order_item') }} AS i
LEFT JOIN {{ ref('mart_orders') }} AS o
    ON o.order_id = i.order_id
LEFT JOIN {{ ref('dim_product') }} AS p
    ON p.product_id = i.product_id

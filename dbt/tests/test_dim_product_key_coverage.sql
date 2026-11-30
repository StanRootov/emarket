WITH missing_keys AS (
    SELECT product_id FROM {{ ref('int_products_current') }}
    EXCEPT
    SELECT product_id FROM {{ ref('dim_product') }}
), unexpected_keys AS (
    SELECT product_id FROM {{ ref('dim_product') }}
    EXCEPT
    SELECT product_id FROM {{ ref('int_products_current') }}
)
SELECT product_id, 'missing' AS violation FROM missing_keys
UNION ALL
SELECT product_id, 'unexpected' AS violation FROM unexpected_keys

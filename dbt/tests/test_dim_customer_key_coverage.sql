WITH missing_keys AS (
    SELECT customer_id FROM {{ ref('int_customers_current') }}
    EXCEPT
    SELECT customer_id FROM {{ ref('dim_customer') }}
), unexpected_keys AS (
    SELECT customer_id FROM {{ ref('dim_customer') }}
    EXCEPT
    SELECT customer_id FROM {{ ref('int_customers_current') }}
)
SELECT customer_id, 'missing' AS violation FROM missing_keys
UNION ALL
SELECT customer_id, 'unexpected' AS violation FROM unexpected_keys

WITH missing_keys AS (
    SELECT payment_type_id FROM {{ ref('int_payment_types_current') }}
    EXCEPT
    SELECT payment_type_id FROM {{ ref('dim_payment_type') }}
), unexpected_keys AS (
    SELECT payment_type_id FROM {{ ref('dim_payment_type') }}
    EXCEPT
    SELECT payment_type_id FROM {{ ref('int_payment_types_current') }}
)
SELECT payment_type_id, 'missing' AS violation FROM missing_keys
UNION ALL
SELECT payment_type_id, 'unexpected' AS violation FROM unexpected_keys

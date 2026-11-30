WITH missing_keys AS (
    SELECT delivery_type_id FROM {{ ref('int_delivery_types_current') }}
    EXCEPT
    SELECT delivery_type_id FROM {{ ref('dim_delivery_type') }}
), unexpected_keys AS (
    SELECT delivery_type_id FROM {{ ref('dim_delivery_type') }}
    EXCEPT
    SELECT delivery_type_id FROM {{ ref('int_delivery_types_current') }}
)
SELECT delivery_type_id, 'missing' AS violation FROM missing_keys
UNION ALL
SELECT delivery_type_id, 'unexpected' AS violation FROM unexpected_keys

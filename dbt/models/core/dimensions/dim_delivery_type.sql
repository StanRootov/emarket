SELECT
    delivery_type_id,
    delivery_type_name,
    description,
    is_active,
    created_at,
    updated_at
FROM {{ ref('int_delivery_types_current') }}

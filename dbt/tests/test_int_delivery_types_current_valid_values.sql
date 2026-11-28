SELECT *
FROM {{ ref('int_delivery_types_current') }}
WHERE btrim(delivery_type_name) = ''

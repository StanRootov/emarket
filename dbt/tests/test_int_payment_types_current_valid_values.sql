SELECT *
FROM {{ ref('int_payment_types_current') }}
WHERE btrim(payment_type_name) = ''

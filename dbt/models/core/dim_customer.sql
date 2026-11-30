SELECT
    customer_id,
    gender,
    is_blocked,
    is_email_verified,
    is_phone_verified,
    created_at AS registered_at,
    updated_at
FROM {{ ref('int_customers_current') }}

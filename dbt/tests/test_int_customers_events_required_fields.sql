SELECT *
FROM {{ ref('int_customers_events') }}
WHERE cdc_operation IN ('r', 'c', 'u')
  AND (
      customer_id IS NULL
      OR is_blocked IS NULL
      OR is_email_verified IS NULL
      OR is_phone_verified IS NULL
      OR created_at IS NULL
      OR updated_at IS NULL
  )

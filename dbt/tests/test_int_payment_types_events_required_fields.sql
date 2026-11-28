SELECT *
FROM {{ ref('int_payment_types_events') }}
WHERE cdc_operation IN ('r', 'c', 'u')
  AND (
      payment_type_id IS NULL
      OR payment_type_name IS NULL
      OR is_active IS NULL
      OR created_at IS NULL
      OR updated_at IS NULL
  )

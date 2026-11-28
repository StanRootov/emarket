SELECT *
FROM {{ ref('int_delivery_types_events') }}
WHERE cdc_operation IN ('r', 'c', 'u')
  AND (
      delivery_type_id IS NULL
      OR delivery_type_name IS NULL
      OR is_active IS NULL
      OR created_at IS NULL
      OR updated_at IS NULL
  )

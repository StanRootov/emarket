SELECT *
FROM {{ ref('int_categories_events') }}
WHERE cdc_operation IN ('r', 'c', 'u')
  AND (
      category_id IS NULL
      OR category_name IS NULL
      OR sort_order IS NULL
      OR is_active IS NULL
      OR created_at IS NULL
      OR updated_at IS NULL
  )

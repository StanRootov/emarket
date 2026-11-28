SELECT *
FROM {{ ref('int_cities_events') }}
WHERE cdc_operation IN ('r', 'c', 'u')
  AND (
      city_id IS NULL
      OR city_code IS NULL
      OR city_name IS NULL
      OR region_name IS NULL
      OR timezone IS NULL
      OR latitude IS NULL
      OR longitude IS NULL
      OR is_active IS NULL
      OR created_at IS NULL
      OR updated_at IS NULL
  )

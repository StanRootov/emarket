SELECT order_id
FROM {{ ref('mart_orders') }}
WHERE local_created_at IS DISTINCT FROM (created_at AT TIME ZONE timezone)
   OR local_hour IS DISTINCT FROM EXTRACT(HOUR FROM local_created_at)::smallint
   OR local_day_of_week IS DISTINCT FROM EXTRACT(ISODOW FROM local_created_at)::smallint

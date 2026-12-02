SELECT
    city_id,
    city_code,
    city_name,
    region_name,
    timezone,
    latitude,
    longitude,
    is_active,
    created_at,
    updated_at
FROM {{ ref('int_cities_current') }}

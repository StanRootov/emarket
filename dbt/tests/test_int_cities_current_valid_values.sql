SELECT city_id, city_code, city_name, region_name, timezone, latitude, longitude
FROM {{ ref('int_cities_current') }}
WHERE latitude NOT BETWEEN -90 AND 90
   OR longitude NOT BETWEEN -180 AND 180
   OR btrim(city_code) = ''
   OR btrim(city_name) = ''
   OR btrim(region_name) = ''
   OR btrim(timezone) = ''

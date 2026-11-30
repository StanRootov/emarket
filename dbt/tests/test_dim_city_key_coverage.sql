WITH missing_keys AS (
    SELECT city_id FROM {{ ref('int_cities_current') }}
    EXCEPT
    SELECT city_id FROM {{ ref('dim_city') }}
), unexpected_keys AS (
    SELECT city_id FROM {{ ref('dim_city') }}
    EXCEPT
    SELECT city_id FROM {{ ref('int_cities_current') }}
)
SELECT city_id, 'missing' AS violation FROM missing_keys
UNION ALL
SELECT city_id, 'unexpected' AS violation FROM unexpected_keys

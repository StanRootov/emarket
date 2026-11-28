SELECT city_id, COUNT(DISTINCT kafka_partition) AS partition_count
FROM {{ ref('int_cities_events') }}
GROUP BY city_id
HAVING COUNT(DISTINCT kafka_partition) > 1

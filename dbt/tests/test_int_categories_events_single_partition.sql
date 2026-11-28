SELECT
    category_id,
    COUNT(DISTINCT kafka_partition) AS partition_count
FROM {{ ref('int_categories_events') }}
GROUP BY category_id
HAVING COUNT(DISTINCT kafka_partition) > 1

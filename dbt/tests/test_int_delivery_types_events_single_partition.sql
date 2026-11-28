SELECT
    delivery_type_id,
    COUNT(DISTINCT kafka_partition) AS partition_count
FROM {{ ref('int_delivery_types_events') }}
GROUP BY delivery_type_id
HAVING COUNT(DISTINCT kafka_partition) > 1

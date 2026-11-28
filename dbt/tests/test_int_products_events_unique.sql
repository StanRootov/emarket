SELECT
    topic,
    kafka_partition,
    kafka_offset,
    COUNT(*) AS duplicate_count
FROM {{ ref('int_products_events') }}
GROUP BY topic, kafka_partition, kafka_offset
HAVING COUNT(*) > 1

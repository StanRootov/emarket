SELECT
    payment_type_id,
    COUNT(DISTINCT kafka_partition) AS partition_count
FROM {{ ref('int_payment_types_events') }}
GROUP BY payment_type_id
HAVING COUNT(DISTINCT kafka_partition) > 1

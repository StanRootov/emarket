SELECT
    order_status_history_id,
    COUNT(DISTINCT kafka_partition) AS partition_count
FROM {{ ref('int_order_status_history_events') }}
GROUP BY order_status_history_id
HAVING COUNT(DISTINCT kafka_partition) > 1

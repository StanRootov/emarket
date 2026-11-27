SELECT
    order_id,
    line_number,
    COUNT(DISTINCT kafka_partition) AS partition_count
FROM {{ ref('int_order_items_events') }}
GROUP BY order_id, line_number
HAVING COUNT(DISTINCT kafka_partition) > 1

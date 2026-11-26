SELECT
    order_id,
    COUNT(DISTINCT kafka_partition) AS partition_count
FROM {{ ref('int_orders_current') }}
GROUP BY order_id
HAVING COUNT(DISTINCT kafka_partition) > 1

SELECT
    customer_id,
    COUNT(DISTINCT kafka_partition) AS partition_count
FROM {{ ref('int_customers_events') }}
GROUP BY customer_id
HAVING COUNT(DISTINCT kafka_partition) > 1

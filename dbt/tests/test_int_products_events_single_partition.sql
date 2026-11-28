SELECT
    product_id,
    COUNT(DISTINCT kafka_partition) AS partition_count
FROM {{ ref('int_products_events') }}
GROUP BY product_id
HAVING COUNT(DISTINCT kafka_partition) > 1

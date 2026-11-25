
  create view "emarket_dwh"."intermediate"."int_orders_events__dbt_tmp"
    
    
  as (
    WITH deduplicated AS (
    SELECT
        order_id,
        order_number,
        customer_id,
        payment_type_id,
        delivery_type_id,
        status,
        reservation_expires_at,
        created_at,
        updated_at,
        ingested_at,
        topic,
        kafka_partition,
        kafka_offset,
        cdc_operation,
        kafka_timestamp_ms,
        row_number() OVER (
            PARTITION BY topic, kafka_partition, kafka_offset
            ORDER BY ingested_at DESC
        ) AS row_num
    FROM "emarket_dwh"."staging"."stg_orders"
)
SELECT order_id,
       order_number,
       customer_id,
       payment_type_id,
       delivery_type_id,
       status,
       reservation_expires_at,
       created_at,
       updated_at,
       ingested_at,
       topic,
       kafka_partition,
       kafka_offset,
       cdc_operation,
       kafka_timestamp_ms
FROM deduplicated
WHERE row_num = 1
  );
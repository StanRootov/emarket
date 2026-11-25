
  create view "emarket_dwh"."staging"."stg_orders__dbt_tmp"
    
    
  as (
    with raw as
(
    select
        topic,
        "partition" as kafka_partition,
        "offset" as kafka_offset,
        kafka_timestamp_ms,
        ingested_at,
        operation as cdc_operation,
        value_json::json as payload
    from "emarket_dwh"."raw_ext"."tb_orders"
),

prepared as
(
    select
        *,
        coalesce(payload -> 'after', payload -> 'before') as row_data
    from raw
)

select
    topic,
    kafka_partition,
    kafka_offset,
    kafka_timestamp_ms,
    ingested_at,
    cdc_operation,

    (row_data ->> 'order_id')::bigint as order_id,
    row_data ->> 'order_number' as order_number,
    (row_data ->> 'customer_id')::bigint as customer_id,
    (row_data ->> 'payment_type_id')::smallint as payment_type_id,
    (row_data ->> 'delivery_type_id')::smallint as delivery_type_id,
    row_data ->> 'status' as status,
    (row_data ->> 'reservation_expires_at')::timestamptz as reservation_expires_at,
    (row_data ->> 'created_at')::timestamptz as created_at,
    (row_data ->> 'updated_at')::timestamptz as updated_at

from prepared
  );
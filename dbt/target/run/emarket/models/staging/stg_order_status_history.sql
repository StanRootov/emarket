
  create view "emarket_dwh"."staging"."stg_order_status_history__dbt_tmp"
    
    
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
    from "emarket_dwh"."raw_ext"."tb_order_status_history"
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

    (row_data ->> 'order_status_history_id')::bigint
        as order_status_history_id,

    (row_data ->> 'order_id')::bigint
        as order_id,

    row_data ->> 'previous_status'
        as previous_status,

    row_data ->> 'current_status'
        as current_status,

    (row_data ->> 'created_at')::timestamptz
        as created_at

from prepared
  );
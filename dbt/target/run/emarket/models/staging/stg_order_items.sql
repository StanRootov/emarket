
  create view "emarket_dwh"."staging"."stg_order_items__dbt_tmp"
    
    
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
    from "emarket_dwh"."raw_ext"."tb_order_items"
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
    (row_data ->> 'line_number')::smallint as line_number,
    (row_data ->> 'product_id')::bigint as product_id,
    (row_data ->> 'quantity')::integer as quantity,
    (row_data ->> 'unit_price')::numeric(12, 2) as unit_price,
    (row_data ->> 'vat_rate')::numeric(5, 2) as vat_rate

from prepared
  );
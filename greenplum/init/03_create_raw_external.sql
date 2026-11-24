CREATE SCHEMA IF NOT EXISTS raw_ext;

DROP EXTERNAL TABLE IF EXISTS raw_ext.tb_orders;

CREATE EXTERNAL TABLE raw_ext.tb_orders
(
    topic               text,
    "partition"         bigint,
    "offset"            bigint,
    kafka_timestamp_ms  bigint,
    ingested_at         timestamp,
    source_schema       text,
    source_table        text,
    operation           text,
    key_json            text,
    value_json          text
)
LOCATION (
    'pxf://emarket-raw/cdc/sales/tb_orders?PROFILE=s3:parquet&SERVER=minio'
)
FORMAT 'CUSTOM' (
    FORMATTER='pxfwritable_import'
);


DROP EXTERNAL TABLE IF EXISTS raw_ext.tb_order_items;

CREATE EXTERNAL TABLE raw_ext.tb_order_items
(
    topic               text,
    "partition"         bigint,
    "offset"            bigint,
    kafka_timestamp_ms  bigint,
    ingested_at         timestamp,
    source_schema       text,
    source_table        text,
    operation           text,
    key_json            text,
    value_json          text
)
LOCATION (
    'pxf://emarket-raw/cdc/sales/tb_order_items?PROFILE=s3:parquet&SERVER=minio'
)
FORMAT 'CUSTOM' (
    FORMATTER='pxfwritable_import'
);


DROP EXTERNAL TABLE IF EXISTS raw_ext.tb_order_status_history;

CREATE EXTERNAL TABLE raw_ext.tb_order_status_history
(
    topic               text,
    "partition"         bigint,
    "offset"            bigint,
    kafka_timestamp_ms  bigint,
    ingested_at         timestamp,
    source_schema       text,
    source_table        text,
    operation           text,
    key_json            text,
    value_json          text
)
LOCATION (
    'pxf://emarket-raw/cdc/sales/tb_order_status_history?PROFILE=s3:parquet&SERVER=minio'
)
FORMAT 'CUSTOM' (
    FORMATTER='pxfwritable_import'
);

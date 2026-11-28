{% macro cdc_metadata_columns() %}

    {{ return([
        'ingested_at',
        'topic',
        'kafka_partition',
        'kafka_offset',
        'cdc_operation',
        'kafka_timestamp_ms',
        'source_lsn',
        'source_ts_ms',
        'debezium_ts_ms',
        'key_json'
    ]) }}

{% endmacro %}

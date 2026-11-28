{% macro cdc_deduplicate(relation, business_columns) %}

{% set columns = business_columns + cdc_metadata_columns() %}

WITH deduplicated AS
(
    SELECT
        {{ columns | join(',\n        ') }},
        row_number() OVER (
            PARTITION BY topic, kafka_partition, kafka_offset
            ORDER BY ingested_at DESC
        ) AS row_num
    FROM {{ relation }}
)

SELECT
    {{ columns | join(',\n    ') }}
FROM deduplicated
WHERE row_num = 1

{% endmacro %}

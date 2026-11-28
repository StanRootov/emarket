{% macro cdc_current_state(relation, business_columns, key_columns) %}

{% set columns = business_columns + cdc_metadata_columns() %}

WITH last_state AS
(
    SELECT
        {{ columns | join(',\n        ') }},
        row_number() OVER (
            PARTITION BY {{ key_columns | join(', ') }}
            ORDER BY kafka_offset DESC
        ) AS row_num
    FROM {{ relation }}
)

SELECT
    {{ columns | join(',\n    ') }}
FROM last_state
WHERE row_num = 1
  AND cdc_operation <> 'd'

{% endmacro %}

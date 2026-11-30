WITH source_statuses AS (
    SELECT status AS status_code FROM {{ ref('int_orders_current') }}
    UNION
    SELECT current_status FROM {{ ref('int_order_status_history_current') }}
    UNION
    SELECT previous_status FROM {{ ref('int_order_status_history_current') }}
    WHERE previous_status IS NOT NULL
)
SELECT s.status_code
FROM source_statuses s
LEFT JOIN {{ ref('dim_order_status') }} d ON d.status_code = s.status_code
WHERE d.status_key IS NULL

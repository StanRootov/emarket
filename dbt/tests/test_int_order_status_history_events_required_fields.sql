SELECT
    order_status_history_id,
    order_id,
    current_status,
    created_at
FROM {{ ref('int_order_status_history_events') }}
WHERE cdc_operation IN ('r', 'c', 'u')
AND (
    order_status_history_id IS NULL
    OR order_id IS NULL
    OR current_status IS NULL
    OR created_at IS NULL
)

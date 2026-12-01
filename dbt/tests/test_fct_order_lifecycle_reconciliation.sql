WITH events AS (
    SELECT
        e.order_id,
        e.status_changed_at,
        e.current_status_key,
        s.status_code,
        ROW_NUMBER() OVER (
            PARTITION BY e.order_id
            ORDER BY e.status_changed_at DESC, e.order_status_history_id DESC
        ) AS rn
    FROM {{ ref('fct_order_status_event') }} AS e
    LEFT JOIN {{ ref('dim_order_status') }} AS s
        ON s.status_key = e.current_status_key
),
status_agg AS (
    SELECT
        order_id,
        MIN(status_changed_at) AS first_event_at,
        MAX(status_changed_at) AS last_event_at,
        MAX(CASE WHEN rn = 1 THEN current_status_key END) AS last_status_key,
        MIN(CASE WHEN status_code = 'paid' THEN status_changed_at END) AS paid_at,
        MIN(CASE WHEN status_code = 'processing' THEN status_changed_at END) AS processing_at,
        MIN(CASE WHEN status_code = 'completed' THEN status_changed_at END) AS completed_at,
        MIN(CASE WHEN status_code = 'cancelled' THEN status_changed_at END) AS cancelled_at
    FROM events
    GROUP BY order_id
)
SELECT o.order_id
FROM {{ ref('fct_order') }} AS o
LEFT JOIN status_agg AS s
    ON s.order_id = o.order_id
WHERE s.order_id IS NULL
   OR s.first_event_at < o.created_at
   OR s.last_event_at > o.updated_at
   OR o.updated_at < o.created_at
   OR o.current_status_key IS DISTINCT FROM s.last_status_key
   OR o.paid_at IS DISTINCT FROM s.paid_at
   OR o.processing_at IS DISTINCT FROM s.processing_at
   OR o.completed_at IS DISTINCT FROM s.completed_at
   OR o.cancelled_at IS DISTINCT FROM s.cancelled_at
   OR o.paid_date_key IS DISTINCT FROM
       TO_CHAR(s.paid_at AT TIME ZONE 'Europe/Moscow', 'YYYYMMDD')::integer
   OR o.completed_date_key IS DISTINCT FROM
       TO_CHAR(s.completed_at AT TIME ZONE 'Europe/Moscow', 'YYYYMMDD')::integer
   OR o.cancelled_date_key IS DISTINCT FROM
       TO_CHAR(s.cancelled_at AT TIME ZONE 'Europe/Moscow', 'YYYYMMDD')::integer
   OR o.payment_duration_sec IS DISTINCT FROM EXTRACT(EPOCH FROM (s.paid_at - o.created_at))::bigint
   OR o.completion_duration_sec IS DISTINCT FROM EXTRACT(EPOCH FROM (s.completed_at - o.created_at))::bigint
   OR o.cancellation_duration_sec IS DISTINCT FROM EXTRACT(EPOCH FROM (s.cancelled_at - o.created_at))::bigint

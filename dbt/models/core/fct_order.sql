WITH items_agg AS (
    SELECT
        oi.order_id,
        COUNT(*) AS line_count,
        SUM(oi.quantity) AS item_quantity,
        SUM(oi.quantity * oi.unit_price) AS order_amount
    FROM {{ ref('int_order_items_current') }} oi
    GROUP BY oi.order_id
),
status_agg AS (
    SELECT
        h.order_id,
        MIN(
                CASE WHEN h.current_status = 'paid'
                    THEN h.created_at
                END
            ) AS paid_at,
        MIN(
                CASE WHEN h.current_status = 'completed'
                    THEN h.created_at
                END
            ) AS completed_at,
        MIN(
                CASE WHEN h.current_status = 'cancelled'
                    THEN h.created_at
                END
            ) AS cancelled_at,
        MIN(
                CASE WHEN h.current_status = 'processing'
                    THEN h.created_at
                END
            ) AS processing_at
    FROM {{ ref('int_order_status_history_current') }} AS h
    GROUP BY h.order_id
)
    SELECT
        o.order_id,
        o.order_number,
        o.customer_id,
        o.city_id,
        o.payment_type_id,
        o.delivery_type_id,
        ds.status_key AS current_status_key,
        TO_CHAR(
            o.created_at AT TIME ZONE 'Europe/Moscow',
            'YYYYMMDD'
        )::integer AS order_date_key,
        TO_CHAR(
            s.paid_at AT TIME ZONE 'Europe/Moscow',
            'YYYYMMDD'
        )::integer AS paid_date_key,
        TO_CHAR(
            s.completed_at AT TIME ZONE 'Europe/Moscow',
            'YYYYMMDD'
        )::integer AS completed_date_key,
        TO_CHAR(
            s.cancelled_at AT TIME ZONE 'Europe/Moscow',
            'YYYYMMDD'
        )::integer AS cancelled_date_key,
        o.created_at,
        o.updated_at,
        s.paid_at,
        s.processing_at,
        s.completed_at,
        s.cancelled_at,
        1 AS order_count,
        COALESCE(i.line_count, 0) AS line_count,
        COALESCE(i.item_quantity, 0) AS item_quantity,
        COALESCE(i.order_amount, 0)::numeric(20, 2) AS order_amount,
        EXTRACT(EPOCH FROM (s.paid_at - o.created_at))::bigint AS payment_duration_sec,
        EXTRACT(EPOCH FROM (s.completed_at - o.created_at))::bigint AS completion_duration_sec,
        EXTRACT(EPOCH FROM (s.cancelled_at - o.created_at))::bigint AS cancellation_duration_sec
    FROM {{ ref('int_orders_current') }} AS o
    LEFT JOIN items_agg AS i
        ON o.order_id = i.order_id
    LEFT JOIN status_agg AS s
        ON o.order_id = s.order_id
    LEFT JOIN {{ ref('dim_order_status') }} AS ds
        ON o.status = ds.status_code

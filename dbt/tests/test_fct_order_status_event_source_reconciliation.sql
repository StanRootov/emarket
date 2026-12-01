SELECT COALESCE(h.order_status_history_id, f.order_status_history_id) AS order_status_history_id
FROM {{ ref('int_order_status_history_current') }} AS h
FULL JOIN {{ ref('fct_order_status_event') }} AS f
    ON f.order_status_history_id = h.order_status_history_id
LEFT JOIN {{ ref('dim_order_status') }} AS prev
    ON prev.status_key = f.previous_status_key
LEFT JOIN {{ ref('dim_order_status') }} AS curr
    ON curr.status_key = f.current_status_key
WHERE h.order_status_history_id IS NULL
   OR f.order_status_history_id IS NULL
   OR f.order_id IS DISTINCT FROM h.order_id
   OR h.previous_status IS DISTINCT FROM prev.status_code
   OR h.current_status IS DISTINCT FROM curr.status_code
   OR f.status_changed_at IS DISTINCT FROM h.created_at
   OR f.status_date_key IS DISTINCT FROM
       TO_CHAR(h.created_at AT TIME ZONE 'Europe/Moscow', 'YYYYMMDD')::integer
   OR f.event_count IS DISTINCT FROM 1

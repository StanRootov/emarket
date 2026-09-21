\set ON_ERROR_STOP on

SELECT order_id
FROM sales.tb_orders
WHERE order_number LIKE 'ORD-TEST-%'
  AND status = 'waiting_for_payment'
ORDER BY order_id DESC
LIMIT 1
\gset

CALL sales.change_order_status(:order_id, 'paid');

SELECT o.order_id,
       o.order_number,
       o.status,
       h.previous_status,
       h.current_status,
       e.event_type,
       e.payload,
       e.created_at
FROM sales.tb_orders AS o
INNER JOIN sales.tb_order_status_history AS h
    ON h.order_id = o.order_id
INNER JOIN outbox.tb_order_events AS e
    ON e.order_id = o.order_id
WHERE o.order_id = :order_id
ORDER BY e.created_at;

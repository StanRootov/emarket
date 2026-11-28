\set ON_ERROR_STOP on

WITH generated_orders AS
(
    SELECT
        generated_number,
        'ORD-TEST-'
            || to_char(clock_timestamp(), 'YYYYMMDDHH24MISSMS')
            || '-'
            || generated_number AS order_number,
        customer.customer_id,
        customer.city_id,
        payment.payment_type_id,
        delivery.delivery_type_id
    FROM generate_series(1, 10) AS generated(generated_number)

    CROSS JOIN LATERAL
    (
        SELECT c.customer_id, a.city_id
        FROM customer.tb_customers AS c
        JOIN customer.tb_customer_addresses AS a
            ON a.customer_id = c.customer_id AND a.is_default
        WHERE generated.generated_number IS NOT NULL
          AND NOT c.is_blocked
        ORDER BY random()
        LIMIT 1
    ) AS customer

    CROSS JOIN LATERAL
    (
        SELECT payment_type_id
        FROM sales.tb_payment_types
        WHERE is_active
          AND generated.generated_number IS NOT NULL
        ORDER BY random()
        LIMIT 1
    ) AS payment

    CROSS JOIN LATERAL
    (
        SELECT delivery_type_id
        FROM sales.tb_delivery_types
        WHERE is_active
          AND generated.generated_number IS NOT NULL
        ORDER BY random()
        LIMIT 1
    ) AS delivery
)
SELECT format(
    $call$
CALL sales.create_order(
    %L::text,
    %s::bigint,
    %s::bigint,
    %s::smallint,
    %s::smallint,
    clock_timestamp() + interval '30 minutes'
);
    $call$,
    order_number,
    customer_id,
    city_id,
    payment_type_id,
    delivery_type_id
)
FROM generated_orders
\gexec

SELECT
    order_id,
    event_type,
    payload,
    created_at
FROM outbox.tb_order_events
ORDER BY created_at DESC
LIMIT 10;

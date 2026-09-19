DO
$$
DECLARE v_customer_id      bigint;
        v_payment_type_id  smallint;
        v_delivery_type_id smallint;
        v_order_number     text;
        i                  integer;
BEGIN
    FOR i IN 1..10 LOOP
        SELECT customer_id
        INTO v_customer_id
        FROM customer.tb_customers
        ORDER BY random()
        LIMIT 1;

        SELECT payment_type_id
        INTO v_payment_type_id
        FROM sales.tb_payment_types
        WHERE is_active
        ORDER BY random()
        LIMIT 1;

        SELECT delivery_type_id
        INTO v_delivery_type_id
        FROM sales.tb_delivery_types
        WHERE is_active
        ORDER BY random()
        LIMIT 1;

        v_order_number :=
            'ORD-TEST-'
            || to_char(clock_timestamp(), 'YYYYMMDDHH24MISSMS')
            || '-'
            || i;

        CALL sales.create_order(
            v_order_number,
            v_customer_id,
            v_payment_type_id,
            v_delivery_type_id,
            clock_timestamp() + interval '30 minutes'
        );
    END LOOP;
END;
$$;

SELECT order_id,
       event_type,
       payload,
       created_at
FROM outbox.tb_order_events
ORDER BY created_at DESC
LIMIT 10;

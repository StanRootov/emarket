\set ON_ERROR_STOP on

BEGIN;

DO $$
DECLARE
    v_number text := 'ORD-CHECK-' || txid_current()::text;
    v_order_id bigint;
    v_items jsonb := '[
        {"line_number": 1, "product_id": 1604, "quantity": 2, "unit_price": 1000, "vat_rate": 10},
        {"line_number": 2, "product_id": 1604, "quantity": 1, "unit_price": 1000, "vat_rate": 10}
    ]';
    v_invalid jsonb;
BEGIN
    CALL sales.create_order(
        p_order_number     => v_number,
        p_customer_id      => 1::bigint,
        p_city_id          => 18::bigint,
        p_payment_type_id  => 3::smallint,
        p_delivery_type_id => 1::smallint,
        p_items            => v_items
    );

    SELECT order_id INTO STRICT v_order_id
    FROM sales.tb_orders
    WHERE order_number = v_number
      AND status = 'waiting_for_payment';

    IF (SELECT count(*) FROM sales.tb_order_items WHERE order_id = v_order_id) <> 2
        OR (SELECT sum(quantity * unit_price) FROM sales.tb_order_items WHERE order_id = v_order_id) IS DISTINCT FROM 3000::numeric
        OR (SELECT count(*) FROM sales.tb_order_status_history WHERE order_id = v_order_id AND previous_status IS NULL AND current_status = 'waiting_for_payment') <> 1
        OR (SELECT count(*) FROM outbox.tb_order_events WHERE order_id = v_order_id AND event_type = 'order.created') <> 1
    THEN
        RAISE EXCEPTION 'Order creation check failed';
    END IF;

    FOREACH v_invalid IN ARRAY ARRAY[NULL::jsonb, 'null'::jsonb, '{}'::jsonb, '[]'::jsonb, '[1]'::jsonb]
    LOOP
        BEGIN
            CALL sales.create_order(
                p_order_number     => v_number || '-INVALID',
                p_customer_id      => 1::bigint,
                p_city_id          => 18::bigint,
                p_payment_type_id  => 3::smallint,
                p_delivery_type_id => 1::smallint,
                p_items            => v_invalid
            );
            RAISE EXCEPTION 'Invalid items accepted: %', v_invalid;
        EXCEPTION WHEN invalid_parameter_value THEN
            NULL;
        END;
    END LOOP;

    BEGIN
        CALL sales.create_order(
            p_order_number     => v_number || '-INVALID',
            p_customer_id      => 1::bigint,
            p_city_id          => 18::bigint,
            p_payment_type_id  => 3::smallint,
            p_delivery_type_id => 1::smallint,
            p_items            => jsonb_set(v_items, '{1,quantity}', '0'::jsonb)
        );
        RAISE EXCEPTION 'Invalid quantity accepted';
    EXCEPTION WHEN check_violation THEN
        NULL;
    END;

    IF EXISTS (SELECT 1 FROM sales.tb_orders WHERE order_number = v_number || '-INVALID')
        OR EXISTS (
            SELECT 1 FROM outbox.tb_order_events
            WHERE payload ->> 'order_number' = v_number || '-INVALID'
        )
    THEN
        RAISE EXCEPTION 'Invalid order was not rolled back';
    END IF;

    RAISE NOTICE 'create_order checks passed';
END;
$$;

ROLLBACK;

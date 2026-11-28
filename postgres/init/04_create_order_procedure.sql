CREATE OR REPLACE PROCEDURE sales.create_order
(
    p_order_number           text,
    p_customer_id            bigint,
    p_city_id                bigint,
    p_payment_type_id        smallint,
    p_delivery_type_id       smallint,
    p_reservation_expires_at timestamptz DEFAULT NULL
)
LANGUAGE plpgsql
AS
$$
DECLARE
    v_order_id   bigint;
    v_created_at timestamptz;
BEGIN
    INSERT INTO sales.tb_orders
    (
        order_number,
        customer_id,
        city_id,
        payment_type_id,
        delivery_type_id,
        status,
        reservation_expires_at
    )
    VALUES
    (
        p_order_number,
        p_customer_id,
        p_city_id,
        p_payment_type_id,
        p_delivery_type_id,
        'waiting_for_payment',
        p_reservation_expires_at
    )
    RETURNING
        order_id,
        created_at
    INTO
        v_order_id,
        v_created_at;

    INSERT INTO sales.tb_order_status_history
    (
        order_id,
        previous_status,
        current_status,
        created_at
    )
    VALUES
    (
        v_order_id,
        NULL,
        'waiting_for_payment',
        v_created_at
    );

    INSERT INTO outbox.tb_order_events
    (
        order_id,
        event_type,
        payload,
        created_at
    )
    VALUES
    (
        v_order_id,
        'order.created',
        jsonb_build_object(
            'order_id', v_order_id,
            'order_number', p_order_number,
            'customer_id', p_customer_id,
            'city_id', p_city_id,
            'created_at', v_created_at
        ),
        v_created_at
    );
END;
$$;

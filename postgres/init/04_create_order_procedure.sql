BEGIN;

DROP PROCEDURE IF EXISTS sales.create_order(text, bigint, bigint, smallint, smallint, timestamptz);

CREATE OR REPLACE PROCEDURE sales.create_order
(
    p_order_number           text,
    p_customer_id            bigint,
    p_city_id                bigint,
    p_payment_type_id        smallint,
    p_delivery_type_id       smallint,
    p_items                  jsonb,
    p_reservation_expires_at timestamptz DEFAULT NULL
)
LANGUAGE plpgsql
AS
$$
DECLARE
    v_order_id   bigint;
    v_created_at timestamptz;
BEGIN
    IF p_items IS NULL OR jsonb_typeof(p_items) <> 'array' THEN
        RAISE EXCEPTION 'p_items must be a non-empty JSON array'
            USING ERRCODE = '22023';
    END IF;

    IF jsonb_array_length(p_items) = 0 THEN
        RAISE EXCEPTION 'p_items must be a non-empty JSON array'
            USING ERRCODE = '22023';
    END IF;

    IF EXISTS (
        SELECT 1
        FROM jsonb_array_elements(p_items) AS item(value)
        WHERE jsonb_typeof(item.value) <> 'object'
    ) THEN
        RAISE EXCEPTION 'p_items must contain JSON objects'
            USING ERRCODE = '22023';
    END IF;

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

    INSERT INTO sales.tb_order_items
    (
        order_id,
        line_number,
        product_id,
        quantity,
        unit_price,
        vat_rate
    )
    SELECT
        v_order_id,
        i.line_number,
        i.product_id,
        i.quantity,
        i.unit_price,
        i.vat_rate
    FROM jsonb_to_recordset(p_items) AS i
    (
        line_number smallint,
        product_id  bigint,
        quantity    integer,
        unit_price  numeric(12, 2),
        vat_rate    numeric(5, 2)
    );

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

COMMIT;

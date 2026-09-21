
CREATE OR REPLACE PROCEDURE sales.change_order_status
(
    p_order_id  bigint,
    p_new_status text
)
LANGUAGE plpgsql
AS
$$
DECLARE
    v_previous_status text;
    v_changed_at timestamptz := clock_timestamp();
BEGIN
    SELECT status
    INTO v_previous_status
    FROM sales.tb_orders
    WHERE order_id = p_order_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Order % not found', p_order_id;
    END IF;

    IF v_previous_status = p_new_status THEN
        RAISE EXCEPTION
            'Order % already has status %',
            p_order_id,
            p_new_status;
    END IF;

    UPDATE sales.tb_orders
    SET
        status = p_new_status,
        updated_at = v_changed_at
    WHERE order_id = p_order_id;

    INSERT INTO sales.tb_order_status_history
    (
        order_id,
        previous_status,
        current_status,
        created_at
    )
    VALUES
    (
        p_order_id,
        v_previous_status,
        p_new_status,
        v_changed_at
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
        p_order_id,
        'order.status_changed',
        jsonb_build_object(
            'order_id', p_order_id,
            'previous_status', v_previous_status,
            'current_status', p_new_status,
            'changed_at', v_changed_at
        ),
        v_changed_at
    );
END;
$$;

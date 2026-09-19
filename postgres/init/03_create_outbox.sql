\set ON_ERROR_STOP on

BEGIN;

CREATE SCHEMA outbox;

CREATE TABLE outbox.tb_order_events
(
    id         uuid        NOT NULL DEFAULT gen_random_uuid(),
    order_id   bigint      NOT NULL,
    event_type text        NOT NULL,
    payload    jsonb       NOT NULL,
    created_at timestamptz NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT primary_key_tb_order_events
        PRIMARY KEY (id)
);

COMMIT;

\set ON_ERROR_STOP on

BEGIN;

CREATE SCHEMA IF NOT EXISTS cdc_control;

CREATE TABLE IF NOT EXISTS cdc_control.debezium_signal
(
    id   varchar(42) PRIMARY KEY,
    type varchar(32) NOT NULL,
    data varchar(2048)
);

COMMIT;

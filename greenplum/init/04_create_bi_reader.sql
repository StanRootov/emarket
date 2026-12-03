DO $$
BEGIN
    IF NOT EXISTS (
        SELECT 1
        FROM pg_roles
        WHERE rolname = 'bi_reader'
    ) THEN
        CREATE ROLE bi_reader
            LOGIN
            NOSUPERUSER
            NOCREATEDB
            NOCREATEROLE;
    END IF;
END
$$;

GRANT CONNECT ON DATABASE emarket_dwh TO bi_reader;

GRANT USAGE ON SCHEMA marts TO bi_reader;

GRANT SELECT ON ALL TABLES IN SCHEMA marts TO bi_reader;

ALTER DEFAULT PRIVILEGES FOR ROLE gpadmin
    IN SCHEMA marts
    GRANT SELECT ON TABLES TO bi_reader;

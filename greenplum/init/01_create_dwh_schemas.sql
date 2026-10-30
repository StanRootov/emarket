CREATE SCHEMA IF NOT EXISTS staging;
CREATE SCHEMA IF NOT EXISTS core;
CREATE SCHEMA IF NOT EXISTS marts;
CREATE SCHEMA IF NOT EXISTS restricted;
CREATE SCHEMA IF NOT EXISTS landing;

COMMENT ON SCHEMA landing IS
    'Technical ingestion layer for source data loaded from Raw/Landing storage before dbt transformations.';

COMMENT ON SCHEMA staging IS
    'Typed, deduplicated and normalized source data before integration.';

COMMENT ON SCHEMA core IS
    'Atomic integrated DWH layer and conformed dimensional entities.';

COMMENT ON SCHEMA marts IS
    'Business-facing dimensional and aggregate marts.';

COMMENT ON SCHEMA restricted IS
    'Restricted analytical data including PII.';

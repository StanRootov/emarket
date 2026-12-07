#!/usr/bin/env bash
set -eu

if [[ -z "${BI_READER_PASSWORD:-}" ]]; then
    echo "BI_READER_PASSWORD is not set, skipping"
    exit 0
fi

/usr/local/greenplum-db/bin/psql \
    -X \
    -v ON_ERROR_STOP=1 \
    -U gpadmin \
    -d emarket_dwh <<'SQL'
\set bi_password `printf '%s' "$BI_READER_PASSWORD"`
ALTER ROLE bi_reader PASSWORD :'bi_password';
\unset bi_password
SQL

SELECT
    COUNT(*) AS row_count,
    MIN(full_date) AS min_date,
    MAX(full_date) AS max_date
FROM {{ ref('dim_date') }}
HAVING COUNT(*) <> DATE '2030-12-31' - DATE '2020-01-01' + 1
    OR MIN(full_date) <> DATE '2020-01-01'
    OR MAX(full_date) <> DATE '2030-12-31'

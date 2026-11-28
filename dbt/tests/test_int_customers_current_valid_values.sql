SELECT *
FROM {{ ref('int_customers_current') }}
WHERE gender NOT IN ('male', 'female')

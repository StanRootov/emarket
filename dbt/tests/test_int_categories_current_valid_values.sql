SELECT *
FROM {{ ref('int_categories_current') }}
WHERE btrim(category_name) = ''
   OR sort_order <= 0
   OR parent_category_id = category_id

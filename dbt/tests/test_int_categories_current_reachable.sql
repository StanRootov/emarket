WITH RECURSIVE category_tree (category_id) AS (
    SELECT category_id
    FROM {{ ref('int_categories_current') }}
    WHERE parent_category_id IS NULL
    UNION ALL
    SELECT child.category_id
    FROM category_tree parent
    JOIN {{ ref('int_categories_current') }} child
        ON child.parent_category_id = parent.category_id
)
SELECT c.category_id, c.parent_category_id
FROM {{ ref('int_categories_current') }} c
LEFT JOIN category_tree t ON t.category_id = c.category_id
WHERE t.category_id IS NULL

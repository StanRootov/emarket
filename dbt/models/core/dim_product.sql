WITH RECURSIVE category_tree (
    category_id,
    category_name,
    root_category_id,
    root_category_name
) AS (
    SELECT
        category_id,
        category_name,
        category_id AS root_category_id,
        category_name AS root_category_name
    FROM {{ ref('int_categories_current') }}
    WHERE parent_category_id IS NULL
      AND is_active
    UNION ALL
    SELECT
        child.category_id,
        child.category_name,
        parent.root_category_id,
        parent.root_category_name
    FROM category_tree parent
    JOIN {{ ref('int_categories_current') }} child
        ON parent.category_id = child.parent_category_id
    WHERE child.is_active
)
SELECT
    p.product_id,
    p.source_product_id,
    p.product_code,
    p.internal_barcode,
    p.title,
    p.brand_name,
    p.category_id,
    c.category_name,
    c.root_category_id,
    c.root_category_name,
    p.units_per_package,
    p.is_markdown,
    p.vat_rate,
    p.is_active,
    p.created_at,
    p.updated_at
FROM {{ ref('int_products_current') }} AS p
JOIN category_tree AS c
    ON p.category_id = c.category_id

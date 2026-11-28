{{ cdc_deduplicate(
    ref('stg_categories'),
    [
        'category_id',
        'parent_category_id',
        'category_name',
        'sort_order',
        'is_active',
        'created_at',
        'updated_at'
    ]
) }}

{{ cdc_current_state(
    ref('int_categories_events'),
    [
        'category_id',
        'parent_category_id',
        'category_name',
        'sort_order',
        'is_active',
        'created_at',
        'updated_at'
    ],
    [
        'category_id'
    ]
) }}

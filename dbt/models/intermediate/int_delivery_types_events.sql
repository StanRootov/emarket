{{ cdc_deduplicate(
    ref('stg_delivery_types'),
    [
        'delivery_type_id',
        'delivery_type_name',
        'description',
        'is_active',
        'created_at',
        'updated_at'
    ]
) }}

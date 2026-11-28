{{ cdc_deduplicate(
    ref('stg_payment_types'),
    [
        'payment_type_id',
        'payment_type_name',
        'description',
        'is_active',
        'created_at',
        'updated_at'
    ]
) }}

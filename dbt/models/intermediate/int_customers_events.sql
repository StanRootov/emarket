{{ cdc_deduplicate(
    ref('stg_customers'),
    [
        'customer_id',
        'gender',
        'is_blocked',
        'is_email_verified',
        'is_phone_verified',
        'created_at',
        'updated_at'
    ]
) }}

{{ cdc_current_state(
    ref('int_customers_events'),
    [
        'customer_id',
        'gender',
        'is_blocked',
        'is_email_verified',
        'is_phone_verified',
        'created_at',
        'updated_at'
    ],
    [
        'customer_id'
    ]
) }}

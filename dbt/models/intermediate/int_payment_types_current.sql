{{ cdc_current_state(
    ref('int_payment_types_events'),
    [
        'payment_type_id',
        'payment_type_name',
        'description',
        'is_active',
        'created_at',
        'updated_at'
    ],
    [
        'payment_type_id'
    ]
) }}

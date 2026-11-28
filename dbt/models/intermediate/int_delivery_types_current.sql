{{ cdc_current_state(
    ref('int_delivery_types_events'),
    [
        'delivery_type_id',
        'delivery_type_name',
        'description',
        'is_active',
        'created_at',
        'updated_at'
    ],
    [
        'delivery_type_id'
    ]
) }}

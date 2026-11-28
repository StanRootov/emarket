{{ cdc_current_state(
    ref('int_cities_events'),
    [
        'city_id',
        'city_code',
        'city_name',
        'region_name',
        'timezone',
        'latitude',
        'longitude',
        'is_active',
        'created_at',
        'updated_at'
    ],
    ['city_id']
) }}

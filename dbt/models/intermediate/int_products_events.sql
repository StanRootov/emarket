{{ cdc_deduplicate(
    ref('stg_products'),
    [
        'product_id',
        'source_product_id',
        'category_id',
        'product_code',
        'internal_barcode',
        'title',
        'brand_name',
        'units_per_package',
        'is_markdown',
        'vat_rate',
        'is_active',
        'created_at',
        'updated_at'
    ]
) }}

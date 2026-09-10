# Логическая DWH-модель

Модель строится вокруг заказов, товарных позиций, переходов статусов и ежедневных snapshots цен и остатков.

| Таблица | Grain |
| --- | --- |
| `fct_order` | один заказ |
| `fct_order_item` | одна строка заказа |
| `fct_order_status_event` | один переход статуса |
| `fct_stock_daily_snapshot` | товар × склад × день |
| `fct_product_price_daily_snapshot` | товар × город × день |
| `agg_customer_monthly_activity` | клиент × месяц |

Conformed dimensions: `dim_date`, `dim_customer`, `dim_product`, `dim_city`, `dim_warehouse`, `dim_payment_type`, `dim_delivery_type`, `dim_order_status`, `dim_property`.

`bridge_product_property` сохраняет динамическую связь товара со свойствами без расширения `dim_product` под каждое свойство.

Схема: [dwh-logical-model.svg](../diagrams/dwh-logical-model.svg).

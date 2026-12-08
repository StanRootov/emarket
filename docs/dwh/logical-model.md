# Логическая модель DWH

Core реализован в Greenplum по модели fact constellation: три факта используют семь согласованных измерений.

## Факты

| Модель | Grain | Логический ключ |
| --- | --- | --- |
| `fct_order` | Один заказ | `order_id` |
| `fct_order_item` | Одна позиция заказа | `order_id`, `line_number` |
| `fct_order_status_event` | Один переход статуса | `order_status_history_id` |

`fct_order` содержит текущее состояние заказа, агрегированные показатели корзины и длительность этапов жизненного цикла.

`fct_order_item` содержит товарные позиции, количество, цену и стоимость строки.

`fct_order_status_event` сохраняет историю переходов статусов.

## Измерения

| Модель | Ключ | Назначение |
| --- | --- | --- |
| `dim_date` | `date_key` | Календарь |
| `dim_customer` | `customer_id` | Покупатели |
| `dim_product` | `product_id` | Товары и иерархия категорий |
| `dim_city` | `city_id` | География и часовые пояса |
| `dim_payment_type` | `payment_type_id` | Способы оплаты |
| `dim_delivery_type` | `delivery_type_id` | Способы доставки |
| `dim_order_status` | `status_key` | Статусы заказов |

В измерениях используются идентификаторы источника, за исключением календарного ключа и ключа статуса.

Измерения отражают текущее состояние сущностей (SCD Type 1). `dim_date` генерируется средствами SQL, `dim_order_status` формируется из статического справочника.

Связи, уникальность и обязательность ключей проверяются dbt-тестами. Ключи на логической диаграмме обозначают аналитические отношения, а не физические PK/FK constraints Greenplum.

## Витрины

| Модель | Grain |
| --- | --- |
| `mart_orders` | Один заказ |
| `mart_order_items` | Одна позиция заказа |
| `mart_sales_daily` | День × город |

- [Диаграмма логической модели](../diagrams/dwh-logical-model.svg)
- [Физический дизайн](physical-design.md)
- [BI design](bi-design.md)
- [Source to DWH mapping](../diagrams/source-to-dwh-mapping.svg)

# Физический дизайн DWH

Greenplum рассматривается как основной кандидат SQL DWH. Решения ниже остаются baseline до проверки на полном проектном workload.

| Объект | Storage | Distribution | Partitioning |
| --- | --- | --- | --- |
| `fct_order_item` | AOCO + ZSTD | `order_id` | month(`order_date`) |
| `fct_order_status_event` | AORO + ZSTD | `order_id` | month(status date) |
| `fct_stock_daily_snapshot` | AOCO baseline | по рабочему ключу после benchmark | month(`snapshot_date`) |
| `dim_customer` | AOCO baseline | после benchmark | без partitioning |

Для чтения Parquet из S3/MinIO планируется проверить PXF.

Distribution, partitioning и storage решают разные задачи. Физическая схема не переносится в логическую DWH-модель.

# PostgreSQL

OLTP-модель интернет-магазина на PostgreSQL 16.

## Файлы

- `init/01_create_emarket.sql` создаёт схемы, таблицы, ограничения и индексы;
- `init/02_fill_emarket.sql` загружает воспроизводимые тестовые данные;

База создаётся Docker-образом через `POSTGRES_DB`. Init SQL не создаёт базу и не переключает соединение через `\\connect`.

## Домены

- `general` — география и общие объекты;
- `customer` — клиенты и адреса;
- `catalog` — каталог, свойства и цены;
- `stock` — склады и текущие остатки;
- `sales` — заказы и история статусов.

## Тестовые данные

При `scale=1` создаётся примерно 20 тыс. клиентов, 5 тыс. товаров, 100 тыс. заказов и около 300 тыс. строк заказов.

Другой масштаб можно загрузить вручную:

```bash
docker compose exec -T postgres \
  psql \
  --username app \
  --dbname emarket \
  -v scale=2 \
  -f /docker-entrypoint-initdb.d/02_fill_emarket.sql
```

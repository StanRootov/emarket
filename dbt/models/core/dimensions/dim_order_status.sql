SELECT
    status_key::smallint AS status_key,
    status_code::text AS status_code,
    status_name::text AS status_name,
    is_final
FROM (VALUES
    (1, 'new', 'Новый', false),
    (2, 'waiting_for_payment', 'Ожидает оплаты', false),
    (3, 'paid', 'Оплачен', false),
    (4, 'processing', 'В обработке', false),
    (5, 'completed', 'Завершён', true),
    (6, 'cancelled', 'Отменён', true)
) AS s(status_key, status_code, status_name, is_final)

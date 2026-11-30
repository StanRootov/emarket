SELECT
    TO_CHAR(d, 'YYYYMMDD')::integer AS date_key,
    d::date AS full_date,
    EXTRACT(YEAR FROM d)::smallint AS year,
    EXTRACT(QUARTER FROM d)::smallint AS quarter,
    EXTRACT(MONTH FROM d)::smallint AS month,
    CASE EXTRACT(MONTH FROM d)
        WHEN 1 THEN 'Январь' WHEN 2 THEN 'Февраль' WHEN 3 THEN 'Март'
        WHEN 4 THEN 'Апрель' WHEN 5 THEN 'Май'     WHEN 6 THEN 'Июнь'
        WHEN 7 THEN 'Июль' WHEN 8 THEN 'Август'  WHEN 9 THEN 'Сентябрь'
        WHEN 10 THEN 'Октябрь' WHEN 11 THEN 'Ноябрь' WHEN 12 THEN 'Декабрь'
    END AS month_name,
    TO_CHAR(d, 'YYYYMM')::integer AS year_month,
    EXTRACT(DAY FROM d)::smallint AS day_of_month,
    EXTRACT(DOY FROM d)::smallint AS day_of_year,
    EXTRACT(ISOYEAR FROM d)::smallint AS iso_year,
    EXTRACT(WEEK FROM d)::smallint AS iso_week,
    EXTRACT(ISODOW FROM d)::smallint AS day_of_week,
    CASE EXTRACT(ISODOW FROM d)
        WHEN 1 THEN 'Понедельник' WHEN 2 THEN 'Вторник'
        WHEN 3 THEN 'Среда' WHEN 4 THEN 'Четверг'
        WHEN 5 THEN 'Пятница' WHEN 6 THEN 'Суббота'
        WHEN 7 THEN 'Воскресенье'
    END AS day_name,
    (EXTRACT(ISODOW FROM d) IN (6, 7)) AS is_weekend,
    DATE_TRUNC('month', d)::date AS month_start_date,
    DATE_TRUNC('week', d)::date AS week_start_date
FROM GENERATE_SERIES(
    '2020-01-01'::timestamp,
    '2030-12-31'::timestamp,
    '1 day'::interval
) AS d

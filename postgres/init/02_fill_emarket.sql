\set ON_ERROR_STOP on
\if :{?scale}
\else
    \set scale 1
\endif
\if :{?seed}
\else
    \set seed 20261128
\endif

SET TIME ZONE 'UTC';
BEGIN;
SET LOCAL synchronous_commit TO off;
SET LOCAL work_mem TO '64MB';

CREATE TEMP TABLE seed_config ON COMMIT DROP AS
SELECT :scale::integer AS scale, :'seed'::text AS seed,
       DATE '2024-11-28' AS start_date,
       TIMESTAMPTZ '2026-11-28 00:00:00+00' AS cutoff;

DO $$
BEGIN
    IF (SELECT scale FROM seed_config) < 1 THEN
        RAISE EXCEPTION 'scale must be positive';
    END IF;
    IF EXISTS (SELECT 1 FROM general.tb_cities)
       OR EXISTS (SELECT 1 FROM sales.tb_orders) THEN
        RAISE EXCEPTION 'Generator requires an empty database. Do not reseed a running CDC source.';
    END IF;
END $$;

-- Independent streams: seed / entity / id / attribute.
CREATE FUNCTION pg_temp.u(p_seed text, p_stream text, p_id bigint)
RETURNS double precision LANGUAGE sql IMMUTABLE STRICT PARALLEL SAFE AS $$
    SELECT (('x' || substr(md5(p_seed || ':' || p_stream || ':' || p_id::text), 1, 8))::bit(32)::bigint)
           / 4294967296.0::double precision;
$$;

\echo 'Cities and dictionaries'
-- Approximate city centre coordinates, WGS84. Demand weights are fictional.
CREATE TEMP TABLE city_profile ON COMMIT DROP AS
SELECT * FROM (VALUES
    ('moscow','Москва','Москва','Europe/Moscow',55.752,37.618,22.0,1.30,0.82,0.85),
    ('saint-petersburg','Санкт-Петербург','Санкт-Петербург','Europe/Moscow',59.939,30.314,12.0,1.18,0.76,0.90),
    ('novosibirsk','Новосибирск','Новосибирская область','Asia/Novosibirsk',55.023,82.932,5.0,1.02,0.61,1.22),
    ('yekaterinburg','Екатеринбург','Свердловская область','Asia/Yekaterinburg',56.857,60.615,5.0,1.04,0.65,1.05),
    ('kazan','Казань','Республика Татарстан','Europe/Moscow',55.789,49.122,4.0,1.05,0.68,0.96),
    ('nizhny-novgorod','Нижний Новгород','Нижегородская область','Europe/Moscow',56.326,44.006,3.8,1.02,0.64,1.00),
    ('chelyabinsk','Челябинск','Челябинская область','Asia/Yekaterinburg',55.161,61.429,3.1,0.92,0.56,1.12),
    ('samara','Самара','Самарская область','Europe/Samara',53.208,50.136,3.2,0.99,0.62,1.04),
    ('omsk','Омск','Омская область','Asia/Omsk',54.992,73.369,2.7,0.91,0.52,1.18),
    ('rostov-on-don','Ростов-на-Дону','Ростовская область','Europe/Moscow',47.220,39.708,3.2,1.00,0.64,1.07),
    ('ufa','Уфа','Республика Башкортостан','Asia/Yekaterinburg',54.743,55.968,2.7,0.95,0.60,1.10),
    ('krasnoyarsk','Красноярск','Красноярский край','Asia/Krasnoyarsk',56.037,92.931,2.8,0.98,0.57,1.25),
    ('perm','Пермь','Пермский край','Asia/Yekaterinburg',58.010,56.250,2.5,0.96,0.59,1.12),
    ('voronezh','Воронеж','Воронежская область','Europe/Moscow',51.668,39.192,2.5,0.94,0.58,1.05),
    ('volgograd','Волгоград','Волгоградская область','Europe/Volgograd',48.714,44.498,2.2,0.90,0.55,1.12),
    ('krasnodar','Краснодар','Краснодарский край','Europe/Moscow',45.045,38.982,3.0,1.02,0.68,1.05),
    ('saratov','Саратов','Саратовская область','Europe/Saratov',51.540,45.990,1.8,0.89,0.52,1.10),
    ('tyumen','Тюмень','Тюменская область','Asia/Yekaterinburg',57.152,65.527,2.0,1.08,0.64,1.13),
    ('tolyatti','Тольятти','Самарская область','Europe/Samara',53.530,49.346,1.4,0.91,0.51,1.08),
    ('izhevsk','Ижевск','Удмуртская Республика','Europe/Samara',56.852,53.199,1.4,0.88,0.50,1.15),
    ('barnaul','Барнаул','Алтайский край','Asia/Barnaul',53.362,83.728,1.3,0.87,0.47,1.22),
    ('ulyanovsk','Ульяновск','Ульяновская область','Europe/Ulyanovsk',54.328,48.386,1.2,0.87,0.50,1.12),
    ('irkutsk','Иркутск','Иркутская область','Asia/Irkutsk',52.297,104.296,1.4,0.95,0.50,1.33),
    ('khabarovsk','Хабаровск','Хабаровский край','Asia/Vladivostok',48.480,135.072,1.4,1.02,0.51,1.40),
    ('yaroslavl','Ярославль','Ярославская область','Europe/Moscow',57.629,39.873,1.3,0.93,0.55,1.08),
    ('vladivostok','Владивосток','Приморский край','Asia/Vladivostok',43.115,131.886,1.4,1.05,0.53,1.38),
    ('makhachkala','Махачкала','Республика Дагестан','Europe/Moscow',42.976,47.503,1.1,0.84,0.48,1.20),
    ('tomsk','Томск','Томская область','Asia/Tomsk',56.498,84.974,1.2,0.91,0.50,1.20),
    ('orenburg','Оренбург','Оренбургская область','Asia/Yekaterinburg',51.768,55.097,1.2,0.87,0.48,1.15),
    ('kemerovo','Кемерово','Кемеровская область','Asia/Novokuznetsk',55.333,86.083,1.1,0.87,0.43,1.25)
) AS v(city_code,city_name,region_name,timezone,latitude,longitude,demand,budget,courier_probability,delay_factor);

INSERT INTO general.tb_cities (city_code,city_name,region_name,timezone,latitude,longitude,created_at,updated_at)
SELECT city_code,city_name,region_name,timezone,latitude,longitude,'2020-01-01','2020-01-01'
FROM city_profile ORDER BY city_code;

CREATE TEMP TABLE city_weights ON COMMIT DROP AS
SELECT c.city_id, c.timezone, p.budget::double precision AS budget,
       p.courier_probability::double precision AS courier_probability,
       p.delay_factor::double precision AS delay_factor,
       (sum(p.demand) OVER (ORDER BY c.city_id) / sum(p.demand) OVER ())::double precision AS upper_bound
FROM general.tb_cities c JOIN city_profile p USING(city_code);
CREATE INDEX ON city_weights(upper_bound);

INSERT INTO catalog.tb_property_value_types (property_value_type_name,description)
VALUES ('text','Text'),('number','Number'),('boolean','Boolean'),('date','ISO date');
INSERT INTO catalog.tb_measures (measure_name,symbol,description,created_at,updated_at)
VALUES ('килограмм','кг','Масса','2020-01-01','2020-01-01'),('месяц','мес.','Период','2020-01-01','2020-01-01'),('дюйм','"','Диагональ','2020-01-01','2020-01-01'),('гигабайт','ГБ','Память','2020-01-01','2020-01-01'),('литр','л','Объём','2020-01-01','2020-01-01'),('ватт','Вт','Мощность','2020-01-01','2020-01-01');
INSERT INTO catalog.tb_categories (parent_category_id,category_name,sort_order,created_at,updated_at)
VALUES (NULL,'Электроника',1,'2020-01-01','2020-01-01'),(NULL,'Бытовая техника',2,'2020-01-01','2020-01-01'),(NULL,'Дом и сад',3,'2020-01-01','2020-01-01'),(NULL,'Красота и здоровье',4,'2020-01-01','2020-01-01'),(NULL,'Продукты питания',5,'2020-01-01','2020-01-01'),
(1,'Смартфоны',10000,'2020-01-01','2020-01-01'),(1,'Ноутбуки',10001,'2020-01-01','2020-01-01'),(1,'Телевизоры',10002,'2020-01-01','2020-01-01'),(1,'Наушники',10003,'2020-01-01','2020-01-01'),(2,'Холодильники',20000,'2020-01-01','2020-01-01'),(2,'Стиральные машины',20001,'2020-01-01','2020-01-01'),(2,'Пылесосы',20002,'2020-01-01','2020-01-01'),(3,'Инструменты',30000,'2020-01-01','2020-01-01'),(3,'Освещение',30001,'2020-01-01','2020-01-01'),(3,'Мебель',30002,'2020-01-01','2020-01-01'),(4,'Косметика',40000,'2020-01-01','2020-01-01'),(4,'Парфюмерия',40001,'2020-01-01','2020-01-01'),(4,'Уход за собой',40002,'2020-01-01','2020-01-01'),(5,'Бакалея',50000,'2020-01-01','2020-01-01'),(5,'Напитки',50001,'2020-01-01','2020-01-01');
INSERT INTO catalog.tb_properties (property_name,description,property_value_type_id,measure_id,sort_order,created_at,updated_at)
VALUES ('Вес','Масса товара',2,1,10,'2020-01-01','2020-01-01'),('Цвет','Цвет товара',1,NULL,20,'2020-01-01','2020-01-01'),('Гарантия','Срок гарантии',2,2,30,'2020-01-01','2020-01-01'),('Хрупкий товар','Условия перевозки',3,NULL,40,'2020-01-01','2020-01-01'),('Дата выпуска','Дата выпуска',4,NULL,50,'2020-01-01','2020-01-01'),('Причина уценки','Причина уценки',1,NULL,60,'2020-01-01','2020-01-01'),('Диагональ экрана','Диагональ',2,3,70,'2020-01-01','2020-01-01'),('Объём памяти','Память',2,4,80,'2020-01-01','2020-01-01');
INSERT INTO sales.tb_payment_types (payment_type_name,description,created_at,updated_at)
VALUES ('Онлайн-оплата','Картой на сайте','2020-01-01','2020-01-01'),('Картой при получении','При выдаче','2020-01-01','2020-01-01'),('Наличными при получении','При выдаче','2020-01-01','2020-01-01');
INSERT INTO sales.tb_delivery_types (delivery_type_name,description,created_at,updated_at)
VALUES ('Курьерская доставка','По адресу','2020-01-01','2020-01-01'),('Самовывоз','В пункте выдачи','2020-01-01','2020-01-01');

CREATE TEMP TABLE category_profile ON COMMIT DROP AS
SELECT * FROM (VALUES
 (6,1,8.0,10000,150000),(7,1,6.0,30000,250000),(8,1,5.0,15000,180000),(9,1,11.0,800,35000),
 (10,2,3.0,25000,180000),(11,2,3.0,20000,100000),(12,2,6.0,3000,80000),
 (13,3,8.0,500,35000),(14,3,6.0,300,20000),(15,3,6.0,3000,120000),
 (16,4,7.0,200,8000),(17,4,3.0,800,25000),(18,4,6.0,150,6000),
 (19,5,12.0,50,1500),(20,5,10.0,80,800)
) AS v(category_id,root_id,demand,min_price,max_price);

\echo 'Products, price tiers and current prices'
WITH base AS (
    SELECT n, 6 + ((n-1)%15)::integer AS category_id,
           (ARRAY['Aster','Boreal','Cobalt','Delta','Element','Fenix','Gravity','Helios','Impulse','Jupiter'])[1+floor(pg_temp.u(cfg.seed,'brand',n)*10)::int] AS brand,
           TIMESTAMPTZ '2022-01-01' + floor(pg_temp.u(cfg.seed,'product-created',n)*800)::int * interval '1 day' AS created_at,
           cfg.seed
    FROM seed_config cfg CROSS JOIN LATERAL generate_series(1,4500*cfg.scale) n
)
INSERT INTO catalog.tb_products (category_id,product_code,internal_barcode,title,brand_name,units_per_package,is_markdown,vat_rate,is_active,created_at,updated_at)
SELECT b.category_id,'PRD-'||lpad(n::text,8,'0'),(2000000000000+n)::text,
       c.category_name||' '||brand||' '||lpad(n::text,5,'0'),brand,
       CASE WHEN b.category_id IN (19,20) THEN (ARRAY[1,2,4,6])[1+floor(pg_temp.u(seed,'pack',n)*4)::int] ELSE 1 END,
       false,CASE WHEN b.category_id=19 AND pg_temp.u(seed,'vat',n)<0.10 THEN 0 WHEN b.category_id IN (19,20) THEN 10 ELSE 22 END,true,b.created_at,b.created_at
FROM base b JOIN catalog.tb_categories c USING(category_id) ORDER BY n;

INSERT INTO catalog.tb_products (source_product_id,category_id,product_code,internal_barcode,title,brand_name,units_per_package,is_markdown,vat_rate,is_active,created_at,updated_at)
SELECT p.product_id,p.category_id,'MD-'||lpad(n::text,8,'0'),(2900000000000+n)::text,
       p.title||' — уценка',p.brand_name,p.units_per_package,true,p.vat_rate,true,
       p.created_at+interval '30 days',p.created_at+interval '30 days'
FROM seed_config cfg CROSS JOIN LATERAL generate_series(1,500*cfg.scale) n
JOIN catalog.tb_products p ON p.product_id=1+floor(pg_temp.u(cfg.seed,'markdown-source',n)*4500*cfg.scale)::bigint
ORDER BY n;

CREATE TEMP TABLE product_base ON COMMIT DROP AS
SELECT p.product_id,
       (cp.min_price * power(cp.max_price::double precision/cp.min_price, power(pg_temp.u(cfg.seed,'base-price',p.product_id),1.6)))::numeric AS base_price
FROM catalog.tb_products p JOIN category_profile cp USING(category_id) CROSS JOIN seed_config cfg
WHERE NOT p.is_markdown;
CREATE UNIQUE INDEX ON product_base(product_id);

INSERT INTO catalog.tb_product_prices(product_id,city_id,amount,created_at,updated_at)
SELECT p.product_id,c.city_id,
       round(b.base_price * (0.92+0.12*c.budget)::numeric *
            CASE WHEN p.is_markdown THEN (0.50+0.35*pg_temp.u(cfg.seed,'markdown-factor',p.product_id))::numeric ELSE 1 END,2),
       p.created_at,p.updated_at
FROM catalog.tb_products p JOIN product_base b ON b.product_id=COALESCE(p.source_product_id,p.product_id)
CROSS JOIN city_weights c CROSS JOIN seed_config cfg;

-- Keep the optional property domain populated without affecting BI metrics.
INSERT INTO catalog.tb_product_property_values(product_id,property_id,value_text,created_at,updated_at)
SELECT p.product_id,v.property_id,v.value_text,p.created_at,p.updated_at
FROM catalog.tb_products p CROSS JOIN seed_config cfg
CROSS JOIN LATERAL (VALUES
 (1,round((0.1+20*pg_temp.u(cfg.seed,'weight',p.product_id))::numeric,2)::text),
 (2,(ARRAY['чёрный','белый','серый','синий'])[1+floor(pg_temp.u(cfg.seed,'color',p.product_id)*4)::int]),
 (3,CASE WHEN p.category_id BETWEEN 6 AND 12 THEN '24' END),
 (4,(p.category_id IN (8,10,11,17))::text),
 (5,(p.created_at::date)::text),
 (6,CASE WHEN p.is_markdown THEN 'повреждена упаковка' END),
 (7,CASE p.category_id WHEN 6 THEN '6.1' WHEN 7 THEN '15.6' WHEN 8 THEN '55' END),
 (8,CASE WHEN p.category_id IN (6,7) THEN (ARRAY['128','256','512'])[1+floor(pg_temp.u(cfg.seed,'memory',p.product_id)*3)::int] END)
) v(property_id,value_text) WHERE v.value_text IS NOT NULL;

INSERT INTO stock.tb_warehouses(city_id,warehouse_name,is_active,created_at,updated_at)
SELECT city_id,city_name||CASE WHEN n=1 THEN ' — центральный склад' ELSE ' — городской склад' END,true,'2022-01-01','2022-01-01'
FROM general.tb_cities CROSS JOIN generate_series(1,2) n ORDER BY city_id,n;
INSERT INTO stock.tb_product_stocks(warehouse_id,product_id,quantity,created_at,updated_at)
SELECT 1+((p.product_id*13+n*7)%60),p.product_id,floor(pg_temp.u(cfg.seed,'stock-'||n,p.product_id)*251)::int,p.created_at,p.updated_at
FROM catalog.tb_products p CROSS JOIN seed_config cfg CROSS JOIN generate_series(1,8) n;

\echo 'Customers and geographic profiles'
WITH base AS (
    SELECT n,cfg.seed,
      pg_temp.u(cfg.seed,'customer-sex',n)<0.48 AS male,
      CASE WHEN pg_temp.u(cfg.seed,'registration-cohort',n)<0.80
        THEN DATE '2020-01-01'+floor(pg_temp.u(cfg.seed,'registration-day',n)*(cfg.start_date-DATE '2020-01-01'))::int
        ELSE cfg.start_date+floor(pg_temp.u(cfg.seed,'registration-day',n)*(cfg.cutoff::date-cfg.start_date-28))::int END AS registered
    FROM seed_config cfg CROSS JOIN LATERAL generate_series(1,20000*cfg.scale) n
)
INSERT INTO customer.tb_customers(last_name,first_name,middle_name,birth_date,gender,email,phone,is_email_verified,is_phone_verified,is_blocked,created_at,updated_at)
SELECT (ARRAY['Иванов','Петров','Смирнов','Кузнецов','Попов','Соколов','Орлов','Морозов'])[1+floor(pg_temp.u(seed,'surname',n)*8)::int]||CASE WHEN male THEN '' ELSE 'а' END,
       CASE WHEN male THEN (ARRAY['Иван','Алексей','Сергей','Дмитрий','Андрей'])[1+floor(pg_temp.u(seed,'name',n)*5)::int]
            ELSE (ARRAY['Анна','Мария','Елена','Ольга','Наталья'])[1+floor(pg_temp.u(seed,'name',n)*5)::int] END,
       CASE WHEN male THEN 'Александрович' ELSE 'Александровна' END,
       DATE '1955-01-01'+floor(pg_temp.u(seed,'birth',n)*17500)::int,
       CASE WHEN male THEN 'male' ELSE 'female' END,
       CASE WHEN n%20<>0 THEN 'customer'||lpad(n::text,8,'0')||'@example.test' END,
       CASE WHEN n%25<>0 THEN '+79'||lpad(n::text,9,'0') END,
       n%20<>0 AND pg_temp.u(seed,'email-verified',n)<0.80,
       n%25<>0 AND pg_temp.u(seed,'phone-verified',n)<0.85,
       pg_temp.u(seed,'blocked',n)<0.01,registered::timestamptz,registered::timestamptz
FROM base ORDER BY n;

CREATE TEMP TABLE customer_profile ON COMMIT DROP AS
SELECT c.customer_id, c.created_at::date AS registered, cw.city_id, cw.timezone,cw.budget,cw.courier_probability,cw.delay_factor,
       pg_temp.u(cfg.seed,'customer-frequency',c.customer_id) AS frequency,
       (0.65+0.9*pg_temp.u(cfg.seed,'customer-budget',c.customer_id))*cw.budget AS spending,
       1+floor(pg_temp.u(cfg.seed,'customer-preference',c.customer_id)*5)::int AS preferred_root,
       CASE WHEN pg_temp.u(cfg.seed,'churn',c.customer_id)<0.12 AND c.created_at::date < cfg.cutoff::date-330
            THEN cfg.cutoff::date-90-floor(pg_temp.u(cfg.seed,'churn-date',c.customer_id)*180)::int
            ELSE cfg.cutoff::date-1 END AS last_day
FROM customer.tb_customers c CROSS JOIN seed_config cfg
CROSS JOIN LATERAL (
    SELECT * FROM city_weights w WHERE w.upper_bound>pg_temp.u(cfg.seed,'customer-city',c.customer_id) ORDER BY upper_bound LIMIT 1
) cw;
CREATE UNIQUE INDEX ON customer_profile(customer_id);

INSERT INTO customer.tb_customer_addresses(customer_id,city_id,street_name,house_number,apartment_number,recipient_name,recipient_phone,is_default,created_at,updated_at)
SELECT c.customer_id,p.city_id,
       (ARRAY['Ленина','Центральная','Молодёжная','Школьная','Садовая','Новая','Советская','Мира'])[1+floor(pg_temp.u(cfg.seed,'street-'||n,c.customer_id)*8)::int],
       (1+floor(pg_temp.u(cfg.seed,'house-'||n,c.customer_id)*250)::int)::text,
       (1+floor(pg_temp.u(cfg.seed,'apartment-'||n,c.customer_id)*500)::int)::text,
       concat_ws(' ',c.first_name,c.last_name),COALESCE(c.phone,'+78'||lpad((c.customer_id*10+n)::text,9,'0')),n=1,c.created_at,c.created_at
FROM customer.tb_customers c JOIN customer_profile p USING(customer_id) CROSS JOIN seed_config cfg
CROSS JOIN LATERAL generate_series(1,CASE WHEN pg_temp.u(cfg.seed,'addresses',c.customer_id)<0.40 THEN 2 ELSE 1 END) n;

\echo 'Order calendar and weighted customer frequency'
CREATE TEMP TABLE calendar_weights ON COMMIT DROP AS
WITH days AS (
  SELECT day::date AS day, cfg.start_date, cfg.cutoff::date AS cutoff
  FROM seed_config cfg CROSS JOIN LATERAL generate_series(cfg.start_date::timestamp,(cfg.cutoff::date-1)::timestamp,interval '1 day') day
), w AS (
  SELECT day, CASE WHEN day IN (DATE '2024-11-29',DATE '2025-11-28',DATE '2026-11-27') THEN 2.5
                   WHEN (extract(month from day)=11 AND extract(day from day) BETWEEN 26 AND 30) THEN 1.65 ELSE 1.0 END AS campaign,
   (1.0+0.08*(day-start_date)/365.0)*
   CASE extract(month from day) WHEN 12 THEN 1.50 WHEN 1 THEN 0.78 WHEN 8 THEN 1.18 WHEN 9 THEN 1.13 ELSE 1.0 END*
   CASE WHEN extract(isodow from day) IN (6,7) THEN 1.18 ELSE 1.0 END*
   CASE WHEN extract(month from day)=3 AND extract(day from day) BETWEEN 5 AND 8 THEN 1.28 ELSE 1.0 END AS base_weight
  FROM days
)
SELECT day,campaign,(sum(base_weight*campaign) OVER(ORDER BY day))::double precision AS upper_bound,
       (sum(base_weight*campaign) OVER(ORDER BY day)-base_weight*campaign)::double precision AS lower_bound
FROM w;
CREATE UNIQUE INDEX ON calendar_weights(day);
CREATE INDEX ON calendar_weights(upper_bound);
ANALYZE calendar_weights;

-- Allocate exactly 100k * scale orders; 0-order customers stay inactive.
CREATE TEMP TABLE customer_counts ON COMMIT DROP AS
WITH desired AS (
 SELECT p.customer_id,
   CASE WHEN frequency<0.10 THEN 0 WHEN frequency<0.35 THEN 1
        WHEN frequency<0.75 THEN 2+floor(pg_temp.u(cfg.seed,'frequency-low',p.customer_id)*4)::int
        WHEN frequency<0.925 THEN 6+floor(pg_temp.u(cfg.seed,'frequency-mid',p.customer_id)*10)::int
        WHEN frequency<0.985 THEN 16+floor(pg_temp.u(cfg.seed,'frequency-high',p.customer_id)*15)::int
        ELSE 31+floor(pg_temp.u(cfg.seed,'frequency-vip',p.customer_id)*20)::int END AS n,
   cfg.scale
 FROM customer_profile p CROSS JOIN seed_config cfg
), allocated AS (
 SELECT customer_id,n,scale,
   CASE WHEN n=0 THEN 0 ELSE 1 END AS min_n,
   (100000*scale-sum(CASE WHEN n>0 THEN 1 ELSE 0 END) OVER())::numeric * greatest(n-1,0)/nullif(sum(greatest(n-1,0)) OVER(),0) AS extra
 FROM desired
), rounded AS (
 SELECT *,min_n+floor(extra)::int AS base_n,
   row_number() OVER(ORDER BY extra-floor(extra) DESC,customer_id) AS remainder_rank
 FROM allocated
)
SELECT customer_id,base_n+CASE WHEN remainder_rank<=100000*scale-sum(base_n) OVER() THEN 1 ELSE 0 END AS order_count
FROM rounded;

CREATE TEMP TABLE planned_orders ON COMMIT DROP AS
WITH numbered AS (
 SELECT row_number() OVER (ORDER BY cc.customer_id,n)::bigint AS oid, p.*
 FROM customer_counts cc JOIN customer_profile p USING(customer_id)
 CROSS JOIN LATERAL generate_series(1,cc.order_count::int) n
), bounds AS (
 SELECT n.*, cfg.seed,cfg.start_date,cfg.cutoff, lo.lower_bound AS lo,hi.upper_bound AS hi
 FROM numbered n CROSS JOIN seed_config cfg
 JOIN calendar_weights lo ON lo.day=greatest(cfg.start_date,n.registered)
 JOIN calendar_weights hi ON hi.day=n.last_day
), picked AS (
 SELECT b.*, d.day,d.campaign,
        pg_temp.u(seed,'order-hour',oid) AS hour_draw,
        pg_temp.u(seed,'order-payment',oid) AS pay_draw,
        pg_temp.u(seed,'order-basket',oid) AS basket_draw
 FROM bounds b CROSS JOIN LATERAL (
    SELECT day,campaign FROM calendar_weights w WHERE w.upper_bound>b.lo+(b.hi-b.lo)*pg_temp.u(b.seed,'order-day',b.oid) ORDER BY upper_bound LIMIT 1
 ) d
), timed AS (
 SELECT *, CASE WHEN hour_draw<0.035 THEN floor(hour_draw/0.035*6)::int
              WHEN hour_draw<0.12 THEN 6+floor((hour_draw-0.035)/0.085*4)::int
              WHEN hour_draw<0.43 THEN 10+floor((hour_draw-0.12)/0.31*7)::int
              WHEN hour_draw<0.92 THEN 17+floor((hour_draw-0.43)/0.49*5)::int
              ELSE 22+floor((hour_draw-0.92)/0.08*2)::int END AS local_hour
 FROM picked
), result AS (
 SELECT oid,customer_id,city_id,seed,cutoff,spending,preferred_root,delay_factor,campaign,day,
        greatest(start_date::timestamptz,registered::timestamptz,
           (day::timestamp+local_hour*interval '1 hour'+floor(pg_temp.u(seed,'order-minute',oid)*60)::int*interval '1 minute') AT TIME ZONE timezone) AS created_at,
        CASE WHEN pay_draw<least(0.82,0.60+0.06*spending) THEN 1 WHEN pay_draw<0.90 THEN 2 ELSE 3 END AS payment_type_id,
        CASE WHEN pg_temp.u(seed,'order-delivery',oid)<courier_probability THEN 1 ELSE 2 END AS delivery_type_id,
        CASE WHEN basket_draw<0.30 THEN 1 WHEN basket_draw<0.56 THEN 2 WHEN basket_draw<0.78 THEN 3 WHEN basket_draw<0.90 THEN 4 WHEN basket_draw<0.97 THEN 5 ELSE 6+floor(pg_temp.u(seed,'basket-tail',oid)*5)::int END AS line_count
 FROM timed
)
SELECT * FROM result;
CREATE UNIQUE INDEX ON planned_orders(oid);

\echo 'Lifecycle events and orders'
-- Payment at pickup/delivery follows a different route from online payment.
CREATE TEMP TABLE lifecycle ON COMMIT DROP AS
WITH times AS (
 SELECT o.*,
   pg_temp.u(seed,'cancel',oid)<CASE WHEN campaign>1 THEN 0.12 ELSE 0.065 END AS cancel,
   (1+floor(pg_temp.u(seed,'wait-min',oid)*3)::int)*interval '1 minute' AS t_wait,
   (1+floor(pg_temp.u(seed,'pay-min',oid)*29)::int)*interval '1 minute' AS t_pay,
   (5+floor(355*power(pg_temp.u(seed,'process-min',oid),2))::int)*interval '1 minute' AS t_process,
   (CASE WHEN delivery_type_id=1 THEN 12+84*power(pg_temp.u(seed,'fulfillment',oid),1.6)
         ELSE 1+47*power(pg_temp.u(seed,'fulfillment',oid),1.8) END * delay_factor *
    CASE WHEN campaign>1 THEN 1.45 ELSE 1.0 END * CASE WHEN pg_temp.u(seed,'long-tail',oid)<0.025 THEN 2.5 ELSE 1 END)*interval '1 hour' AS t_fulfill
 FROM planned_orders o
), events AS (
 SELECT t.oid,v.step,v.status,v.event_at
 FROM times t CROSS JOIN LATERAL (VALUES
    (1,'new',created_at,true),
    (2,CASE WHEN payment_type_id=1 THEN 'waiting_for_payment' ELSE 'processing' END,
       created_at+CASE WHEN payment_type_id=1 THEN t_wait ELSE t_process END,true),
    (3,CASE WHEN cancel THEN 'cancelled' ELSE 'paid' END,
       created_at+CASE WHEN cancel AND payment_type_id=1 THEN t_wait+interval '30 minutes'
                       WHEN cancel THEN t_process+t_fulfill*0.4
                       WHEN payment_type_id=1 THEN t_wait+t_pay ELSE t_process+t_fulfill END,true),
    (4,CASE WHEN payment_type_id=1 THEN 'processing' ELSE 'completed' END,
       created_at+CASE WHEN payment_type_id=1 THEN t_wait+t_pay+t_process ELSE t_process+t_fulfill+interval '2 minutes' END,NOT cancel),
    (5,'completed',created_at+t_wait+t_pay+t_process+t_fulfill,NOT cancel AND payment_type_id=1)
 ) v(step,status,event_at,enabled)
 WHERE v.enabled AND v.event_at<t.cutoff
)
SELECT oid,step,lag(status) OVER(PARTITION BY oid ORDER BY step) AS previous_status,status,event_at FROM events;
CREATE INDEX ON lifecycle(oid,step DESC);
ANALYZE lifecycle;

INSERT INTO sales.tb_orders(order_number,customer_id,city_id,payment_type_id,delivery_type_id,status,reservation_expires_at,created_at,updated_at)
SELECT 'ORD-'||lpad(p.oid::text,10,'0'),p.customer_id,p.city_id,p.payment_type_id,p.delivery_type_id,l.status,
       CASE WHEN l.status='waiting_for_payment' THEN l.event_at+interval '30 minutes' END,p.created_at,l.event_at
FROM planned_orders p CROSS JOIN LATERAL (SELECT status,event_at FROM lifecycle l WHERE l.oid=p.oid ORDER BY step DESC LIMIT 1) l
ORDER BY p.oid;

-- Keep a mapping instead of assuming generated identity equals oid.
CREATE TEMP TABLE order_map ON COMMIT DROP AS
SELECT p.*,o.order_id FROM planned_orders p JOIN sales.tb_orders o ON o.order_number='ORD-'||lpad(p.oid::text,10,'0');
CREATE UNIQUE INDEX ON order_map(oid);

INSERT INTO sales.tb_order_delivery_addresses(order_id,city_id,street_name,house_number,building_number,apartment_number,entrance,floor,intercom,recipient_name,recipient_phone,delivery_comment,created_at,updated_at)
SELECT o.order_id,o.city_id,a.street_name,a.house_number,a.building_number,a.apartment_number,a.entrance,a.floor,a.intercom,a.recipient_name,a.recipient_phone,a.delivery_comment,o.created_at,o.created_at
FROM sales.tb_orders o JOIN customer.tb_customer_addresses a ON a.customer_id=o.customer_id AND a.is_default WHERE o.delivery_type_id=1;

\echo 'Category affinity, SKU popularity and shopping baskets'
-- Each category has three price tiers; a fixed random rank gives a long tail of demand.
CREATE TEMP TABLE sku_pools ON COMMIT DROP AS
WITH ranked AS (
 SELECT p.product_id,p.category_id,
    ntile(3) OVER(PARTITION BY p.category_id ORDER BY b.base_price*CASE WHEN p.is_markdown THEN 0.65 ELSE 1 END,p.product_id) AS tier,
    pg_temp.u(cfg.seed,'sku-popularity',p.product_id) AS popularity
 FROM catalog.tb_products p JOIN product_base b ON b.product_id=COALESCE(p.source_product_id,p.product_id) CROSS JOIN seed_config cfg
)
SELECT category_id,tier,array_agg(product_id ORDER BY popularity,product_id) AS ids FROM ranked GROUP BY category_id,tier;
CREATE UNIQUE INDEX ON sku_pools(category_id,tier);
ANALYZE sku_pools;

CREATE TEMP TABLE order_categories ON COMMIT DROP AS
SELECT o.*,chosen.category_id AS main_category
FROM order_map o CROSS JOIN LATERAL (
 SELECT category_id FROM (
  SELECT category_id,sum(weight) OVER(ORDER BY category_id)/sum(weight) OVER() AS upper_bound FROM (
    SELECT cp.category_id,cp.demand::double precision *
       CASE WHEN cp.root_id=o.preferred_root THEN 1.8 ELSE 1 END *
       CASE WHEN cp.root_id IN (1,2) THEN o.spending ELSE 1.0/sqrt(o.spending) END *
       CASE WHEN o.campaign>1 AND cp.root_id=1 THEN 1.65
            WHEN extract(month from o.day)=3 AND cp.root_id=4 THEN 1.35
            WHEN extract(month from o.day) IN (8,9) AND cp.category_id=7 THEN 1.55
            WHEN extract(month from o.day)=12 AND cp.root_id IN (1,4,5) THEN 1.20 ELSE 1 END AS weight
    FROM category_profile cp
  ) weights
 ) cdf WHERE upper_bound>pg_temp.u(o.seed,'order-main-category',o.oid) ORDER BY category_id LIMIT 1
) chosen;

WITH lines AS (
 SELECT o.*,n AS line_no, o.oid*16+n AS line_seed,
        pg_temp.u(o.seed,'basket-category',o.oid*16+n) AS cat_draw,
        pg_temp.u(o.seed,'basket-tier',o.oid*16+n) AS tier_draw
 FROM order_categories o CROSS JOIN LATERAL generate_series(1,o.line_count) n
), line_categories AS (
 SELECT *,CASE WHEN line_no=1 OR cat_draw<0.58 THEN main_category
   WHEN cat_draw<0.85 THEN CASE main_category WHEN 6 THEN 9 WHEN 7 THEN 9 WHEN 9 THEN 6 WHEN 16 THEN 18 WHEN 18 THEN 16 WHEN 19 THEN 20 WHEN 20 THEN 19 ELSE main_category END
   ELSE 6+floor(pg_temp.u(seed,'basket-extra-category',line_seed)*15)::int END AS category_id,
   CASE WHEN tier_draw<greatest(0.12,0.55-0.20*spending) THEN 1
        WHEN tier_draw<greatest(0.50,0.91-0.16*spending) THEN 2 ELSE 3 END AS tier
 FROM lines
), picks AS (
 SELECT l.*,s.ids[1+floor(power(pg_temp.u(l.seed,'basket-sku',line_seed),2.6)*cardinality(s.ids))::int] AS product_id
 FROM line_categories l JOIN sku_pools s USING(category_id,tier)
), aggregated AS (
 SELECT order_id,product_id,min(line_no) AS first_line,
        sum(CASE WHEN category_id IN (19,20) THEN 1+floor(pg_temp.u(seed,'quantity',line_seed)*4)::int
                 WHEN category_id IN (9,13,14,16,18) AND pg_temp.u(seed,'quantity',line_seed)<0.18 THEN 2 ELSE 1 END)::integer AS quantity,
        min(city_id) AS city_id,min(seed) AS seed,min(oid) AS oid,min(campaign) AS campaign
 FROM picks GROUP BY order_id,product_id
)
INSERT INTO sales.tb_order_items(order_id,line_number,product_id,quantity,unit_price,vat_rate)
SELECT a.order_id,row_number() OVER(PARTITION BY a.order_id ORDER BY first_line)::smallint,a.product_id,a.quantity,
       round(pr.amount * CASE WHEN campaign>1 THEN (0.80+0.15*pg_temp.u(a.seed,'campaign-price-'||a.product_id,a.oid))::numeric ELSE 1 END,2),p.vat_rate
FROM aggregated a JOIN catalog.tb_products p USING(product_id)
JOIN catalog.tb_product_prices pr ON pr.product_id=a.product_id AND pr.city_id=a.city_id;

INSERT INTO sales.tb_order_status_history(order_id,previous_status,current_status,created_at)
SELECT o.order_id,l.previous_status,l.status,l.event_at FROM lifecycle l JOIN order_map o USING(oid) ORDER BY o.order_id,l.step;

-- Hard checks before commit; a failure aborts bootstrap.
DO $$
BEGIN
 IF (SELECT count(*) FROM sales.tb_orders) <> (SELECT 100000*scale FROM seed_config) THEN RAISE EXCEPTION 'Order count mismatch'; END IF;
 IF EXISTS (SELECT 1 FROM sales.tb_orders o WHERE NOT EXISTS (SELECT 1 FROM sales.tb_order_items i WHERE i.order_id=o.order_id)) THEN RAISE EXCEPTION 'Empty basket'; END IF;
 IF EXISTS (SELECT 1 FROM sales.tb_orders o JOIN customer.tb_customers c USING(customer_id) WHERE o.created_at<c.created_at OR o.updated_at<o.created_at OR o.updated_at>=(SELECT cutoff FROM seed_config)) THEN RAISE EXCEPTION 'Order chronology'; END IF;
 IF EXISTS (SELECT 1 FROM sales.tb_order_items i JOIN sales.tb_orders o USING(order_id) JOIN catalog.tb_products p USING(product_id) WHERE p.created_at>o.created_at) THEN RAISE EXCEPTION 'Product chronology'; END IF;
 IF EXISTS (SELECT 1 FROM sales.tb_orders o LEFT JOIN sales.tb_order_delivery_addresses a USING(order_id) WHERE (o.delivery_type_id=1 AND (a.city_id IS NULL OR a.city_id<>o.city_id)) OR (o.delivery_type_id=2 AND a.order_id IS NOT NULL)) THEN RAISE EXCEPTION 'Delivery geography'; END IF;
END $$;
COMMIT;
ANALYZE;
\echo 'Synthetic dataset v2 created'
SELECT 'orders' AS entity,count(*) FROM sales.tb_orders UNION ALL SELECT 'order_items',count(*) FROM sales.tb_order_items UNION ALL SELECT 'status_history',count(*) FROM sales.tb_order_status_history UNION ALL SELECT 'customers',count(*) FROM customer.tb_customers UNION ALL SELECT 'products',count(*) FROM catalog.tb_products;

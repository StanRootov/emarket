\set ON_ERROR_STOP on
\pset pager off
SET TIME ZONE 'UTC';
\if :{?scale}
\else
    \set scale 1
\endif

\echo '01. Hard quality gates (all violations must be zero)'
CREATE TEMP TABLE quality_checks AS
WITH history AS (
    SELECT h.*,
        row_number() OVER (PARTITION BY order_id ORDER BY created_at,order_status_history_id) AS rn,
        lag(current_status) OVER (PARTITION BY order_id ORDER BY created_at,order_status_history_id) AS expected_previous,
        row_number() OVER (PARTITION BY order_id ORDER BY created_at DESC,order_status_history_id DESC) AS last_rn
    FROM sales.tb_order_status_history h
), checks AS (
    SELECT 'order count' AS check_name, abs(count(*)-100000*:scale)::bigint AS violations FROM sales.tb_orders
    UNION ALL SELECT 'customer count',abs(count(*)-20000*:scale) FROM customer.tb_customers
    UNION ALL SELECT 'product count',abs(count(*)-5000*:scale) FROM catalog.tb_products
    UNION ALL SELECT 'orders without items',count(*) FROM sales.tb_orders o WHERE NOT EXISTS (SELECT 1 FROM sales.tb_order_items i WHERE i.order_id=o.order_id)
    UNION ALL SELECT 'orders without history',count(*) FROM sales.tb_orders o WHERE NOT EXISTS (SELECT 1 FROM sales.tb_order_status_history h WHERE h.order_id=o.order_id)
    UNION ALL SELECT 'customer chronology',count(*) FROM sales.tb_orders o JOIN customer.tb_customers c USING(customer_id) WHERE o.created_at<c.created_at
    UNION ALL SELECT 'product chronology',count(*) FROM sales.tb_order_items i JOIN sales.tb_orders o USING(order_id) JOIN catalog.tb_products p USING(product_id) WHERE p.created_at>o.created_at
    UNION ALL SELECT 'order date range',count(*) FROM sales.tb_orders WHERE created_at<TIMESTAMPTZ '2024-11-28' OR created_at>=TIMESTAMPTZ '2026-11-28' OR updated_at<created_at OR updated_at>=TIMESTAMPTZ '2026-11-28'
    UNION ALL SELECT 'history chronology',count(*) FROM history h JOIN sales.tb_orders o USING(order_id) WHERE h.created_at<o.created_at OR h.created_at>=TIMESTAMPTZ '2026-11-28' OR (h.rn=1 AND h.created_at<>o.created_at)
    UNION ALL SELECT 'history chain',count(*) FROM history WHERE previous_status IS DISTINCT FROM expected_previous OR (rn=1 AND current_status<>'new')
    UNION ALL SELECT 'last status mismatch',count(*) FROM history h JOIN sales.tb_orders o USING(order_id) WHERE h.last_rn=1 AND (h.current_status<>o.status OR h.created_at<>o.updated_at)
    UNION ALL SELECT 'invalid lifecycle route',count(*) FROM history h JOIN sales.tb_orders o USING(order_id)
      WHERE NOT ( (h.rn=1 AND h.current_status='new' AND h.previous_status IS NULL)
        OR (h.rn>1 AND CASE WHEN o.payment_type_id=1 THEN
         (h.previous_status,h.current_status) IN (('new','waiting_for_payment'),('waiting_for_payment','paid'),('waiting_for_payment','cancelled'),('paid','processing'),('processing','completed'))
         ELSE (h.previous_status,h.current_status) IN (('new','processing'),('processing','paid'),('processing','cancelled'),('paid','completed')) END))
    UNION ALL SELECT 'old unfinished orders',count(*) FROM sales.tb_orders WHERE created_at<TIMESTAMPTZ '2026-11-28'-interval '30 days' AND status NOT IN ('completed','cancelled')
    UNION ALL SELECT 'delivery geography',count(*) FROM sales.tb_orders o LEFT JOIN sales.tb_order_delivery_addresses a USING(order_id) WHERE (o.delivery_type_id=1 AND (a.city_id IS NULL OR a.city_id<>o.city_id)) OR (o.delivery_type_id=2 AND a.order_id IS NOT NULL)
    UNION ALL SELECT 'cities without orders',count(*) FROM general.tb_cities c WHERE NOT EXISTS (SELECT 1 FROM sales.tb_orders o WHERE o.city_id=c.city_id)
    UNION ALL SELECT 'unused subcategories',count(*) FROM catalog.tb_categories c WHERE c.parent_category_id IS NOT NULL AND NOT EXISTS (SELECT 1 FROM catalog.tb_products p JOIN sales.tb_order_items i USING(product_id) WHERE p.category_id=c.category_id)
    UNION ALL SELECT 'unused payment types',count(*) FROM sales.tb_payment_types p WHERE NOT EXISTS (SELECT 1 FROM sales.tb_orders o WHERE o.payment_type_id=p.payment_type_id)
    UNION ALL SELECT 'unused delivery types',count(*) FROM sales.tb_delivery_types d WHERE NOT EXISTS (SELECT 1 FROM sales.tb_orders o WHERE o.delivery_type_id=d.delivery_type_id)
    UNION ALL SELECT 'markdown price bounds',count(*) FROM catalog.tb_products p JOIN catalog.tb_product_prices a USING(product_id) JOIN catalog.tb_product_prices b ON b.product_id=p.source_product_id AND b.city_id=a.city_id WHERE p.is_markdown AND (a.amount<b.amount*0.50-0.01 OR a.amount>b.amount*0.85+0.01)
)
SELECT * FROM checks;
TABLE quality_checks;
DO $$ BEGIN IF EXISTS (SELECT 1 FROM quality_checks WHERE violations<>0) THEN RAISE EXCEPTION 'Synthetic data quality gate failed'; END IF; END $$;

\echo '02. Monthly orders and completed GMV (Moscow business calendar)'
WITH amounts AS (SELECT order_id,sum(quantity*unit_price) AS amount FROM sales.tb_order_items GROUP BY order_id)
SELECT date_trunc('month',o.created_at AT TIME ZONE 'Europe/Moscow')::date AS month,
       count(*) AS orders,count(*) FILTER(WHERE status='completed') AS completed,
       round(sum(a.amount) FILTER(WHERE status='completed'),2) AS gmv,
       round(avg(a.amount) FILTER(WHERE status='completed'),2) AS aov,
       round(100.0*count(*) FILTER(WHERE status='cancelled')/count(*),2) AS cancelled_pct
FROM sales.tb_orders o JOIN amounts a USING(order_id) GROUP BY 1 ORDER BY 1;

\echo '03. City profiles'
WITH amounts AS (SELECT order_id,sum(quantity*unit_price) AS amount FROM sales.tb_order_items GROUP BY order_id)
SELECT c.city_name,count(*) AS orders,
       round(100.0*count(*)/sum(count(*)) OVER(),2) AS order_share_pct,
       round(sum(a.amount) FILTER(WHERE o.status='completed'),2) AS gmv,
       round(avg(a.amount) FILTER(WHERE o.status='completed'),2) AS aov,
       round(100.0*count(*) FILTER(WHERE delivery_type_id=1)/count(*),2) AS courier_pct
FROM sales.tb_orders o JOIN amounts a USING(order_id) JOIN general.tb_cities c USING(city_id)
GROUP BY c.city_name ORDER BY orders DESC;

\echo '04. Categories, price spread and sales'
SELECT root.category_name AS category,leaf.category_name AS subcategory,
       count(*) AS order_lines,sum(i.quantity) AS units,
       round(avg(i.unit_price),2) AS avg_price,
       round(sum(i.quantity*i.unit_price) FILTER(WHERE o.status='completed'),2) AS completed_gmv
FROM sales.tb_order_items i JOIN sales.tb_orders o USING(order_id) JOIN catalog.tb_products p USING(product_id)
JOIN catalog.tb_categories leaf ON leaf.category_id=p.category_id JOIN catalog.tb_categories root ON root.category_id=leaf.parent_category_id
GROUP BY 1,2 ORDER BY 1,completed_gmv DESC;

\echo '05. Basket size'
SELECT lines,count(*) AS orders FROM (SELECT order_id,count(*) AS lines FROM sales.tb_order_items GROUP BY order_id) b GROUP BY lines ORDER BY lines;

\echo '06. Customer frequency'
WITH counts AS (SELECT c.customer_id,count(o.order_id) AS orders FROM customer.tb_customers c LEFT JOIN sales.tb_orders o USING(customer_id) GROUP BY c.customer_id), bands AS (
 SELECT CASE WHEN orders=0 THEN 0 WHEN orders=1 THEN 1 WHEN orders<=5 THEN 2 WHEN orders<=15 THEN 3 WHEN orders<=30 THEN 4 ELSE 5 END AS band,orders FROM counts
)
SELECT (ARRAY['0','1','2-5','6-15','16-30','31+'])[band+1] AS frequency,count(*) AS customers,sum(orders) AS orders FROM bands GROUP BY band ORDER BY band;

\echo '07. Delivery, cancellation and completion time (mature cohort)'
SELECT d.delivery_type_name,count(*) AS orders,
       round(100.0*count(*) FILTER(WHERE status='cancelled')/count(*),2) AS cancelled_pct,
       round((percentile_cont(0.50) WITHIN GROUP (ORDER BY extract(epoch FROM o.updated_at-o.created_at)/3600) FILTER(WHERE status='completed'))::numeric,2) AS p50_hours,
       round((percentile_cont(0.95) WITHIN GROUP (ORDER BY extract(epoch FROM o.updated_at-o.created_at)/3600) FILTER(WHERE status='completed'))::numeric,2) AS p95_hours
FROM sales.tb_orders o JOIN sales.tb_delivery_types d USING(delivery_type_id)
WHERE o.created_at<TIMESTAMPTZ '2026-11-28'-interval '14 days' GROUP BY d.delivery_type_name ORDER BY 1;

\echo '08. Campaign effect (mature November 2025 cohort, Moscow time)'
WITH daily AS (SELECT (created_at AT TIME ZONE 'Europe/Moscow')::date AS day,count(*) AS orders,count(*) FILTER(WHERE status='cancelled') AS cancelled FROM sales.tb_orders GROUP BY 1)
SELECT CASE WHEN day BETWEEN DATE '2025-11-26' AND DATE '2025-11-30' THEN 'campaign' ELSE 'baseline' END AS period,
       round(avg(orders),2) AS orders_per_day,round(100.0*sum(cancelled)/sum(orders),2) AS cancelled_pct
FROM daily WHERE day BETWEEN DATE '2025-11-01' AND DATE '2025-11-30' GROUP BY 1 ORDER BY 1;

\echo '09. Pareto: GMV share of top 20% of sold SKUs'
WITH revenue AS (SELECT i.product_id,sum(i.quantity*i.unit_price) AS gmv FROM sales.tb_order_items i JOIN sales.tb_orders o USING(order_id) WHERE o.status='completed' GROUP BY i.product_id), ranked AS (
 SELECT gmv,row_number() OVER(ORDER BY gmv DESC,product_id) AS rn,count(*) OVER() AS n FROM revenue
)
SELECT count(*) AS sold_skus,round(100.0*sum(gmv) FILTER(WHERE rn<=ceil(n*0.20))/nullif(sum(gmv),0),2) AS top_20_gmv_pct FROM ranked;

\echo '10. Payment methods and local-hour activity'
SELECT p.payment_type_name,count(*) AS orders FROM sales.tb_orders o JOIN sales.tb_payment_types p USING(payment_type_id) GROUP BY 1 ORDER BY 2 DESC;
SELECT extract(hour FROM o.created_at AT TIME ZONE c.timezone)::int AS local_hour,count(*) AS orders FROM sales.tb_orders o JOIN general.tb_cities c USING(city_id) GROUP BY 1 ORDER BY 1;

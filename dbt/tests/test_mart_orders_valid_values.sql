SELECT order_id
FROM {{ ref('mart_orders') }}
WHERE order_count IS DISTINCT FROM 1
   OR order_count IS DISTINCT FROM (
       completed_order_count + cancelled_order_count + open_order_count
   )
   OR gmv_completed IS DISTINCT FROM (
       CASE WHEN status_code = 'completed' THEN order_amount ELSE 0 END
   )
   OR completed_order_count IS DISTINCT FROM (
       CASE WHEN status_code = 'completed' THEN 1 ELSE 0 END
   )
   OR cancelled_order_count IS DISTINCT FROM (
       CASE WHEN status_code = 'cancelled' THEN 1 ELSE 0 END
   )
   OR open_order_count IS DISTINCT FROM (
       CASE WHEN NOT is_final THEN 1 ELSE 0 END
   )
   OR local_hour IS NULL
   OR local_hour NOT BETWEEN 0 AND 23
   OR local_day_of_week IS NULL
   OR local_day_of_week NOT BETWEEN 1 AND 7

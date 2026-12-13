-- =====================================================================
-- OLIST BRAZILIAN E-COMMERCE | PostgreSQL analysis (database: olist_db)
--
-- Part A  Setup: integrity checks, keys, indexes, helper views
-- Part B  Business questions: question, query, insight, recommended action
-- Part C  Power BI reconciliation: queries used to verify every dashboard number
--
-- Metric definitions used in this file
--   GMV             = SUM(payment_value) over all order statuses. Olist is a marketplace, so its real
--                     revenue is a commission that is not in the data. Do not call GMV "revenue".
--   Item sales      = SUM(order_items.price), excludes freight
--   Customer        = customer_unique_id (customer_id changes with every order, never count people with it)
--   Repeat customer = customer_unique_id with 2+ orders
--   Late delivery   = Part B compares calendar dates (delivered date > estimated date).
--                     Part C compares full timestamps. See the NOTE at the top of Part C.
-- =====================================================================

-- #####################################################################
-- PART A | SETUP AND DATA INTEGRITY
-- #####################################################################

-- A1. Row counts, key uniqueness, orphan rows and review duplicates
 SELECT 'customers' AS table_name, COUNT(*) AS n FROM customers
UNION ALL SELECT 'orders', COUNT(*) FROM orders
UNION ALL SELECT 'order_items', COUNT(*) FROM order_items
UNION ALL SELECT 'payment', COUNT(*) FROM payment
UNION ALL SELECT 'reviews', COUNT(*) FROM reviews
UNION ALL SELECT 'products', COUNT(*) FROM products
UNION ALL SELECT 'sellers', COUNT(*) FROM sellers
UNION ALL SELECT 'geolocation', COUNT(*) FROM geolocation
UNION ALL SELECT 'rfm', COUNT(*) FROM rfm;

SELECT 'customers.customer_id' AS key_check, COUNT(*) AS total_rows, COUNT(DISTINCT customer_id) AS distinct_keys FROM customers
UNION ALL SELECT 'orders.order_id', COUNT(*), COUNT(DISTINCT order_id) FROM orders
UNION ALL SELECT 'products.product_id', COUNT(*), COUNT(DISTINCT product_id) FROM products
UNION ALL SELECT 'sellers.seller_id', COUNT(*), COUNT(DISTINCT seller_id) FROM sellers
UNION ALL SELECT 'rfm.customer_unique_id', COUNT(*), COUNT(DISTINCT customer_unique_id) FROM rfm
UNION ALL SELECT 'order_items (order_id, order_item_id)', COUNT(*), COUNT(DISTINCT (order_id, order_item_id)) FROM order_items
UNION ALL SELECT 'payment (order_id, payment_sequential)', COUNT(*), COUNT(DISTINCT (order_id, payment_sequential)) FROM payment
UNION ALL SELECT 'reviews.review_id', COUNT(*), COUNT(DISTINCT review_id) FROM reviews
UNION ALL SELECT 'reviews.order_id', COUNT(*), COUNT(DISTINCT order_id) FROM reviews;

SELECT 'orders without customer' AS check_name, COUNT(*) AS n FROM orders o LEFT JOIN customers c ON o.customer_id = c.customer_id WHERE c.customer_id IS NULL
UNION ALL SELECT 'order_items without order', COUNT(*) FROM order_items i LEFT JOIN orders o ON i.order_id = o.order_id WHERE o.order_id IS NULL
UNION ALL SELECT 'order_items without product', COUNT(*) FROM order_items i LEFT JOIN products p ON i.product_id = p.product_id WHERE p.product_id IS NULL
UNION ALL SELECT 'order_items without seller', COUNT(*) FROM order_items i LEFT JOIN sellers s ON i.seller_id = s.seller_id WHERE s.seller_id IS NULL
UNION ALL SELECT 'payment without order', COUNT(*) FROM payment p LEFT JOIN orders o ON p.order_id = o.order_id WHERE o.order_id IS NULL
UNION ALL SELECT 'reviews without order', COUNT(*) FROM reviews r LEFT JOIN orders o ON r.order_id = o.order_id WHERE o.order_id IS NULL
UNION ALL SELECT 'orders without items (info)', COUNT(*) FROM orders o LEFT JOIN order_items i ON o.order_id = i.order_id WHERE i.order_id IS NULL;

SELECT COUNT(*) AS total_rows,
       COUNT(DISTINCT review_id) AS distinct_review_id,
       COUNT(DISTINCT order_id) AS distinct_order_id,
       COUNT(DISTINCT (review_id, order_id)) AS distinct_pairs
FROM reviews;

SELECT n_reviews, COUNT(*) AS n_orders
FROM (SELECT order_id, COUNT(*) AS n_reviews FROM reviews GROUP BY order_id) t
GROUP BY n_reviews
ORDER BY n_reviews;

-- A2. Primary keys and foreign keys
ALTER TABLE customers   ADD PRIMARY KEY (customer_id);
ALTER TABLE orders      ADD PRIMARY KEY (order_id);
ALTER TABLE products    ADD PRIMARY KEY (product_id);
ALTER TABLE sellers     ADD PRIMARY KEY (seller_id);
ALTER TABLE order_items ADD PRIMARY KEY (order_id, order_item_id);
ALTER TABLE payment     ADD PRIMARY KEY (order_id, payment_sequential);
ALTER TABLE rfm         ADD PRIMARY KEY (customer_unique_id);

ALTER TABLE orders      ADD CONSTRAINT fk_orders_customer FOREIGN KEY (customer_id) REFERENCES customers (customer_id);
ALTER TABLE order_items ADD CONSTRAINT fk_items_order     FOREIGN KEY (order_id)   REFERENCES orders (order_id);
ALTER TABLE order_items ADD CONSTRAINT fk_items_product   FOREIGN KEY (product_id) REFERENCES products (product_id);
ALTER TABLE order_items ADD CONSTRAINT fk_items_seller    FOREIGN KEY (seller_id)  REFERENCES sellers (seller_id);
ALTER TABLE payment     ADD CONSTRAINT fk_payment_order   FOREIGN KEY (order_id)   REFERENCES orders (order_id);
ALTER TABLE reviews     ADD CONSTRAINT fk_reviews_order   FOREIGN KEY (order_id)   REFERENCES orders (order_id);

-- A3. Indexes
CREATE INDEX idx_orders_customer  ON orders (customer_id);
CREATE INDEX idx_orders_purchase  ON orders (order_purchase_timestamp);
CREATE INDEX idx_items_product    ON order_items (product_id);
CREATE INDEX idx_items_seller     ON order_items (seller_id);
CREATE INDEX idx_reviews_order    ON reviews (order_id);
CREATE INDEX idx_customers_unique ON customers (customer_unique_id);
CREATE INDEX idx_customers_zip    ON customers (customer_zip_code_prefix);
CREATE INDEX idx_sellers_zip      ON sellers (seller_zip_code_prefix);
CREATE INDEX idx_geo_zip          ON geolocation (geolocation_zip_code_prefix);
ANALYZE;

-- A4. Verify the constraints were created
SELECT conrelid::regclass AS table_name, conname, contype
FROM pg_constraint
WHERE connamespace = 'public'::regnamespace
ORDER BY 1, 2;

-- A5. View order_review: one review per order (latest review wins).
--     The reviews table has more rows than orders, so joining it directly would double count.
CREATE VIEW order_review AS
SELECT order_id, review_score
FROM (
    SELECT order_id, review_score,
           ROW_NUMBER() OVER (PARTITION BY order_id
                              ORDER BY review_creation_date DESC, review_answer_timestamp DESC, review_id DESC) AS rn
    FROM reviews
) t
WHERE rn = 1;
SELECT COUNT(*) AS n, COUNT(DISTINCT order_id) AS n_orders FROM order_review;

-- A6. View order_money: payment total and item total (price + freight) per order.
--     Payments and items are both many rows per order, so they are summed separately first.
CREATE VIEW order_money AS
WITH pay AS (
    SELECT order_id, SUM(payment_value) AS pay_total
    FROM payment
    GROUP BY order_id
),
itm AS (
    SELECT order_id, SUM(price + freight_value) AS item_total
    FROM order_items
    GROUP BY order_id
)
SELECT o.order_id, o.order_status, pay.pay_total, itm.item_total
FROM orders o
LEFT JOIN pay ON o.order_id = pay.order_id
LEFT JOIN itm ON o.order_id = itm.order_id; 

-- A7. Schema listing
SELECT table_name, column_name, data_type
FROM information_schema.columns
WHERE table_schema = 'public'
ORDER BY table_name, ordinal_position;

SELECT conrelid::regclass AS table_name, conname, contype
FROM pg_constraint
WHERE connamespace = 'public'::regnamespace AND contype IN ('p', 'f')
ORDER BY contype, table_name;

-- #####################################################################
-- PART B | BUSINESS QUESTIONS
-- #####################################################################

-- ---------------------------------------------------------------------
-- TOPIC 0 | Payment reconciliation: payment total vs item price + freight
-- Business question: Can payment_value be trusted as the GMV figure?
-- Insight:
--   Payment total R$16,008,872.12 vs items + freight R$15,843,553.24: a 1.04% difference (see result notes below).
--   Most of the gap comes from 775 orders that have no items but carry R$162,591.95 (mostly unavailable and canceled).
-- Recommended action (hypothesis to test, not proven by this data):
--   Report the headline number as GMV, not net revenue, and flag orders without items in every revenue view.
-- ---------------------------------------------------------------------

--Q1: payment total vs item price + freight
SELECT ROUND(SUM(pay_total)::numeric, 2)  AS payment_total,
       ROUND(SUM(item_total)::numeric, 2) AS items_plus_freight_total,
       ROUND((SUM(pay_total) - SUM(item_total))::numeric, 2) AS difference,
       ROUND((100.0 * (SUM(pay_total) - SUM(item_total)) / SUM(item_total))::numeric, 2) AS difference_pct
FROM order_money;

-- Breakdown of where the difference comes from
SELECT ROUND(SUM(pay_total) FILTER (WHERE item_total IS NULL)::numeric, 2) AS payment_of_orders_without_items,
       ROUND(SUM(item_total) FILTER (WHERE pay_total IS NULL)::numeric, 2) AS items_of_orders_without_payment,
       ROUND(SUM(pay_total - item_total)::numeric, 2) AS net_diff_orders_with_both
FROM order_money;

-- Q2: orders without items and the payment value they carry
SELECT COUNT(*) AS orders_without_items,
       ROUND(SUM(pay_total)::numeric, 2) AS payment_value_they_carry
FROM order_money
WHERE item_total IS NULL;

SELECT order_status, COUNT(*) AS n_orders, ROUND(SUM(pay_total)::numeric, 2) AS payment_value
FROM order_money
WHERE item_total IS NULL
GROUP BY order_status
ORDER BY n_orders DESC;

-- Q3: orders that have both: how large is the difference?
SELECT COUNT(*) AS orders_compared,
       COUNT(*) FILTER (WHERE ABS(pay_total - item_total) > 1) AS differ_by_more_than_1,
       COUNT(*) FILTER (WHERE pay_total - item_total >  1) AS payment_higher,
       COUNT(*) FILTER (WHERE pay_total - item_total < -1) AS payment_lower
FROM order_money
WHERE pay_total IS NOT NULL AND item_total IS NOT NULL;

-- Reading the result: if the 'payment higher' bucket shows clearly more installments, that supports an
-- interest/fee hypothesis (not proof: the dataset has no interest field). If installments do not differ,
-- the cause is not visible in the data.
WITH pay_info AS (
    SELECT order_id, MAX(payment_installments) AS max_installments, COUNT(*) AS n_payment_rows
    FROM payment
    GROUP BY order_id
)
SELECT CASE WHEN m.pay_total - m.item_total >  1 THEN 'payment higher'
            WHEN m.pay_total - m.item_total < -1 THEN 'payment lower'
            ELSE 'match (within R$1)' END AS bucket,
       COUNT(*) AS n_orders,
       ROUND(AVG(pinfo.max_installments), 1) AS avg_installments,
       ROUND(AVG(pinfo.n_payment_rows), 2) AS avg_payment_rows,
       ROUND(AVG(m.pay_total - m.item_total)::numeric, 2) AS avg_diff
FROM order_money m
JOIN pay_info pinfo ON m.order_id = pinfo.order_id
WHERE m.pay_total IS NOT NULL AND m.item_total IS NOT NULL
GROUP BY 1
ORDER BY n_orders DESC;

-- Q4: orders without a payment record
SELECT COUNT(*) AS orders_without_payment
FROM order_money
WHERE pay_total IS NULL;

SELECT order_id, order_status, item_total
FROM order_money
WHERE pay_total IS NULL;
-- Q1 result: payment_total = 16008872.12; items_plus_freight_total = 15843553.24; difference = 165318.88 (1.04%)
-- Breakdown: 162591.95 (orders without items) - 143.46 (order without payment) + 2870.39 (orders with both) = 165318.88
-- Q2 result: 775 orders without items carry 162591.95 (603 unavailable, 164 canceled, 5 created, 2 invoiced, 1 shipped)
-- Q3 result: 98665 orders compared; 249 differ by more than R$1 (232 payment higher, 17 lower); higher group avg installments 6.6 vs 2.9
-- Q4 result: 1 delivered order (bfbd0f9b...) has items (R$143.46) but no payment record

-- ---------------------------------------------------------------------
-- TOPIC 1 | Monthly GMV trend
-- Business question: How has monthly revenue trended, and is the growth coming from more orders or higher order value?
-- Grain: one row per month; months before 2017-01 and after 2018-08 are excluded (incomplete data)
-- Insight:
--   Jan 2017 to Aug 2018: orders grew 8.1x (800 to 6,512) and GMV 7.4x (R$138K to R$1.02M), but AOV fell 9% (R$173 to R$157). AOV stays between R$147 and R$174 in every month, so growth is volume-driven.
--   Peak month is Nov 2017 (7,544 orders, R$1.19M GMV, +62.9% orders vs Oct). From Jan to Aug 2018 growth levels off at about 6,200 to 7,300 orders and R$1.0M to R$1.2M GMV per month.
--   Jan 2017 is a very small base (800 orders), so the early growth rates look larger than they are.
--   The Power BI trend chart shows GMV rising through 2017 while AOV stays roughly flat, so growth is volume-driven.
-- Recommended action (hypothesis to test, not proven by this data):
--   Focus on basket building (bundles, free-shipping thresholds) as well as acquisition.
-- ---------------------------------------------------------------------

WITH order_pay AS (
    SELECT order_id, SUM(payment_value) AS order_value
    FROM payment
    GROUP BY order_id
),
monthly AS (
    SELECT DATE_TRUNC('month', o.order_purchase_timestamp) AS month,
           COUNT(*) AS n_orders,
           COUNT(op.order_id) AS paid_orders,
           SUM(op.order_value) AS revenue
    FROM orders o
    LEFT JOIN order_pay op ON o.order_id = op.order_id
    GROUP BY 1
),
metrics AS (
    SELECT month, n_orders, revenue,
           revenue / NULLIF(paid_orders, 0) AS aov
    FROM monthly
    WHERE month >= DATE '2017-01-01' AND month < DATE '2018-09-01'
),
with_prev AS (
    SELECT *,
           LAG(n_orders) OVER (ORDER BY month) AS prev_orders,
           LAG(revenue)  OVER (ORDER BY month) AS prev_revenue,
           LAG(aov)      OVER (ORDER BY month) AS prev_aov
    FROM metrics
)
SELECT month,
       n_orders,
       ROUND(revenue::numeric, 2) AS revenue,
       ROUND(aov::numeric, 2) AS aov,
       ROUND(((n_orders - prev_orders) * 100.0 / NULLIF(prev_orders, 0))::numeric, 1) AS orders_mom_pct,
       ROUND(((revenue - prev_revenue) * 100.0 / NULLIF(prev_revenue, 0))::numeric, 1) AS revenue_mom_pct,
       ROUND(((aov - prev_aov) * 100.0 / NULLIF(prev_aov, 0))::numeric, 1) AS aov_mom_pct
FROM with_prev
ORDER BY month;

SELECT COUNT(*) AS orders_in_window
FROM orders
WHERE order_purchase_timestamp >= DATE '2017-01-01' AND order_purchase_timestamp < DATE '2018-09-01';
-- expect 99092 (= 99441 - 349 orders in excluded months)

SELECT ROUND(SUM(p.payment_value)::numeric, 2) AS revenue_in_window
FROM payment p JOIN orders o ON p.order_id = o.order_id
WHERE o.order_purchase_timestamp >= DATE '2017-01-01' AND o.order_purchase_timestamp < DATE '2018-09-01';
-- expect 15944480.57 (= 16008872.12 - 64391.55 in excluded months)

-- ---------------------------------------------------------------------
-- TOPIC 1b | The Nov 2017 spike
-- Business question: Is the Nov 2017 peak a few big days, and which categories drove it?
-- Insight:
--   Black Friday (24 Nov 2017) alone had 1,176 orders, 15.6% of the month and about 6.6x the Nov 1-23 daily average (about 178 orders). The top 3 days (24, 25 and 27 Nov) had 2,078 orders, 27.5% of the month.
--   The Oct to Nov increase (4,631 to 7,544 orders) is spread across many categories. bed_bath_table added the most (+370 orders, 12.8% of the increase), then furniture_decor (+275), garden_tools (+216), health_beauty (+199) and computers_accessories (+176). The top 10 categories explain about 68% of the increase.
--   furniture_decor and garden_tools roughly doubled their orders (265 to 540 and 212 to 428).
-- Recommended action (hypothesis to test, not proven by this data):
--   Plan stock and carrier capacity for peak days (Nov 2017 is also one of the months with many late deliveries, see Topic 3), starting with the categories that drove the spike.
-- ---------------------------------------------------------------------

-- 1b-i: orders per day in Nov 2017
 WITH daily AS (
    SELECT DATE_TRUNC('day', order_purchase_timestamp) AS order_day,
           COUNT(*) AS n_orders
    FROM orders
    WHERE order_purchase_timestamp >= DATE '2017-11-01'
      AND order_purchase_timestamp <  DATE '2017-12-01'
    GROUP BY 1
)
SELECT order_day, n_orders,
       ROUND(100.0 * n_orders / SUM(n_orders) OVER (), 1) AS pct_of_month
FROM daily
ORDER BY order_day;
-- 1b-ii: share of the top 3 days in Nov 2017
WITH daily AS (
    SELECT DATE_TRUNC('day', order_purchase_timestamp) AS order_day, COUNT(*) AS n_orders
    FROM orders
    WHERE order_purchase_timestamp >= DATE '2017-11-01'
      AND order_purchase_timestamp <  DATE '2017-12-01'
    GROUP BY 1
),
ranked AS (
    SELECT order_day, n_orders, ROW_NUMBER() OVER (ORDER BY n_orders DESC) AS rn
    FROM daily
)
SELECT SUM(n_orders) FILTER (WHERE rn <= 3) AS top3_orders,
       SUM(n_orders) AS month_orders,
       ROUND(100.0 * SUM(n_orders) FILTER (WHERE rn <= 3) / SUM(n_orders), 1) AS top3_share_pct
FROM ranked;

-- 1b-iii: which categories drove the Oct to Nov 2017 increase (first item of each order)
WITH order_cat AS (
    SELECT o.order_id,
           DATE_TRUNC('month', o.order_purchase_timestamp) AS month,
           p.product_category_name_english AS category
    FROM orders o
    JOIN order_items oi ON o.order_id = oi.order_id AND oi.order_item_id = 1
    JOIN products p ON oi.product_id = p.product_id
    WHERE o.order_purchase_timestamp >= DATE '2017-10-01'
      AND o.order_purchase_timestamp <  DATE '2017-12-01'
),
by_cat AS (
    SELECT category,
           COUNT(*) FILTER (WHERE month = DATE '2017-10-01') AS oct_orders,
           COUNT(*) FILTER (WHERE month = DATE '2017-11-01') AS nov_orders
    FROM order_cat
    GROUP BY category
)
SELECT category, oct_orders, nov_orders,
       nov_orders - oct_orders AS increase,
       ROUND(100.0 * (nov_orders - oct_orders) / SUM(nov_orders - oct_orders) OVER (), 1) AS share_of_increase_pct
FROM by_cat
ORDER BY increase DESC
LIMIT 10;
-- Validation: the oct_orders and nov_orders totals above should match these counts
SELECT DATE_TRUNC('month', o.order_purchase_timestamp) AS month,
       COUNT(DISTINCT o.order_id) AS orders_with_items
FROM orders o
JOIN order_items oi ON o.order_id = oi.order_id
WHERE o.order_purchase_timestamp >= DATE '2017-10-01'
  AND o.order_purchase_timestamp <  DATE '2017-12-01'
GROUP BY 1
ORDER BY 1;

-- ---------------------------------------------------------------------
-- TOPIC 2 | States that drive GMV
-- Business question: Which customer states drive the revenue, and how concentrated is it?
-- Insight:
--   7 of 27 states (SP, RJ, MG, RS, PR, SC, BA) generate 80.9% of GMV; SP alone is 37.5% of GMV and 42.0% of orders.
-- Recommended action (hypothesis to test, not proven by this data):
--   Treat SP, RJ and MG as the core markets and measure delivery and retention there first.
-- ---------------------------------------------------------------------

WITH order_pay AS (
    SELECT order_id, SUM(payment_value) AS order_value
    FROM payment
    GROUP BY order_id
),
state_rev AS (
    SELECT c.customer_state,
           COUNT(*) AS n_orders,
           SUM(op.order_value) AS revenue
    FROM orders o
    JOIN customers c ON o.customer_id = c.customer_id
    LEFT JOIN order_pay op ON o.order_id = op.order_id
    GROUP BY c.customer_state
),
ranked AS (
    SELECT customer_state, n_orders, revenue,
           RANK() OVER (ORDER BY revenue DESC) AS revenue_rank,
           100.0 * revenue / SUM(revenue) OVER () AS share_pct,
           100.0 * SUM(revenue) OVER (ORDER BY revenue DESC) / SUM(revenue) OVER () AS cum_share_pct
    FROM state_rev
)
SELECT customer_state, n_orders, ROUND(revenue::numeric, 2) AS revenue, revenue_rank,
       ROUND(share_pct::numeric, 1) AS share_pct, ROUND(cum_share_pct::numeric, 1) AS cum_share_pct
FROM ranked
ORDER BY revenue_rank;

-- Variation: how many states make up 80% of GMV (replace the final SELECT with this):
/* SELECT MIN(revenue_rank) AS states_for_80pct FROM ranked WHERE cum_share_pct >= 80; */

-- ---------------------------------------------------------------------
-- TOPIC 2b | Freight share and order value by state
-- Business question: What share of payment value is freight in each customer state, and does it explain order value differences?
-- Grain: one row per customer state (orders that have both items and a payment record)
-- Insight:
--   Order value rises with distance from SP (R$143 in SP vs R$208 in CE and R$265 in PB).
--   Far states pay about 2-3x freight per order, but freight explains only about 20-42% (median 30%) of the gap vs SP; the rest is higher item prices (cause not verified).
-- Recommended action (hypothesis to test, not proven by this data):
--   Test regional fulfilment or freight subsidies for distant states before treating freight as the main lever.
-- ---------------------------------------------------------------------

-- Business question2: What share of payment value is freight in each customer state, and does it explain order value differences?
-- Grain: one row per customer state (orders with both items and a payment record)
-- Share = SUM(freight) / SUM(payment_value) per state
-- Validation: orders = 98665; payment total = 15846280.17; price + freight = 15843409.78

WITH pay AS (
    SELECT order_id, SUM(payment_value) AS pay_total
    FROM payment
    GROUP BY order_id
),
itm AS (
    SELECT order_id, SUM(price) AS item_price, SUM(freight_value) AS freight
    FROM order_items
    GROUP BY order_id
),
state_money AS (
    SELECT c.customer_state,
           COUNT(*)            AS n_orders,
           SUM(pay.pay_total)  AS payment_total,
           SUM(itm.item_price) AS price_total,
           SUM(itm.freight)    AS freight_total
    FROM orders o
    JOIN customers c ON o.customer_id = c.customer_id
    JOIN pay ON o.order_id = pay.order_id
    JOIN itm ON o.order_id = itm.order_id
    GROUP BY c.customer_state
)
SELECT customer_state,
       n_orders,
       ROUND((payment_total / n_orders)::numeric, 2) AS avg_order_value,
       ROUND((price_total   / n_orders)::numeric, 2) AS avg_item_price,
       ROUND((freight_total / n_orders)::numeric, 2) AS avg_freight,
       ROUND((100.0 * freight_total / payment_total)::numeric, 1) AS freight_pct_of_payment
FROM state_money
ORDER BY avg_order_value DESC;

-- Validation (replace the final SELECT of Query A with this):
/*SELECT SUM(n_orders) AS orders,
       ROUND(SUM(payment_total)::numeric, 2) AS payment_total,
       ROUND((SUM(price_total) + SUM(freight_total))::numeric, 2) AS items_plus_freight
FROM state_money;*/

-- Optional Query B: correlation between order value and freight (one number)
-- same pay, itm, state_money CTEs as above, then:
/*SELECT COUNT(*) AS states_used,
       ROUND(CORR(payment_total / n_orders, freight_total / n_orders)::numeric, 2) AS corr_aov_vs_freight,
       ROUND(CORR(payment_total / n_orders, price_total   / n_orders)::numeric, 2) AS corr_aov_vs_item_price
FROM state_money
WHERE n_orders >= 500; */

-- Query C: split the order-value gap vs SP into an item-price part and a freight part (SP = baseline: biggest state, lowest AOV)
WITH pay AS (
    SELECT order_id, SUM(payment_value) AS pay_total
    FROM payment
    GROUP BY order_id
),
itm AS (
    SELECT order_id, SUM(price) AS item_price, SUM(freight_value) AS freight
    FROM order_items
    GROUP BY order_id
),
state_avg AS (
    SELECT c.customer_state,
           COUNT(*) AS n_orders,
           AVG(pay.pay_total)  AS avg_order_value,
           AVG(itm.item_price) AS avg_item_price,
           AVG(itm.freight)    AS avg_freight
    FROM orders o
    JOIN customers c ON o.customer_id = c.customer_id
    JOIN pay ON o.order_id = pay.order_id
    JOIN itm ON o.order_id = itm.order_id
    GROUP BY c.customer_state
)
SELECT s.customer_state, s.n_orders,
       ROUND((s.avg_order_value - b.avg_order_value)::numeric, 2) AS gap_vs_sp,
       ROUND((s.avg_item_price  - b.avg_item_price)::numeric, 2)  AS from_item_price,
       ROUND((s.avg_freight     - b.avg_freight)::numeric, 2)     AS from_freight,
       ROUND((100.0 * (s.avg_freight - b.avg_freight)
              / NULLIF((s.avg_item_price - b.avg_item_price) + (s.avg_freight - b.avg_freight), 0))::numeric, 0) AS freight_share_of_gap_pct
FROM state_avg s
CROSS JOIN (SELECT * FROM state_avg WHERE customer_state = 'SP') b
WHERE s.customer_state <> 'SP' AND s.n_orders >= 500
ORDER BY gap_vs_sp DESC;

-- ---------------------------------------------------------------------
-- TOPIC 3 | Late delivery and customer reviews
-- Business question: Where does Olist deliver late, and does lateness hurt customer reviews?
-- Grain: delivered orders; late = delivered date after estimated date (calendar date)
-- Insight:
--   Late deliveries are rare overall (6.8% of 96,470 delivered orders) but concentrated: Nov 2017 and Feb-Mar 2018 hold 22% of delivered orders and 48% of late orders (Mar 2018 alone: 19.0% late).
--   SP (37.5% of GMV) is late 4.5% of the time (8.8-day average delivery); RJ is late 12.1% (15.3 days) and BA 12.2% (19.3 days).
--   Average review: 4.29 on time, 3.29 for 1-3 days late, about 1.7 beyond 8 days. Late orders are about 7% of orders but about 32% of 1-2 star reviews.
-- Recommended action (hypothesis to test, not proven by this data):
--   Review carrier performance for RJ and BA, and plan capacity for the Nov and Feb-Mar peaks.
--   Do not read on-time rate alone: delivery estimates are padded (see Topic 6, Q4).
-- ---------------------------------------------------------------------

SELECT COUNT(*) AS late_by_timestamp_but_not_by_date
FROM orders
WHERE order_status = 'delivered' AND order_delivered_customer_date IS NOT NULL
  AND order_delivered_customer_date > order_estimated_delivery_date
  AND order_delivered_customer_date::date <= order_estimated_delivery_date::date;

--Query 1: month-wise late share
WITH delivered AS (
    SELECT order_id,
           DATE_TRUNC('month', order_purchase_timestamp) AS month,
           (order_delivered_customer_date::date > order_estimated_delivery_date::date) AS is_late
    FROM orders
    WHERE order_status = 'delivered'
      AND order_delivered_customer_date IS NOT NULL
)
SELECT month,
       COUNT(*) AS delivered_orders,
       COUNT(*) FILTER (WHERE is_late) AS late_orders,
       ROUND(100.0 * COUNT(*) FILTER (WHERE is_late) / COUNT(*), 1) AS late_pct
FROM delivered
GROUP BY ROLLUP (month)
ORDER BY month NULLS LAST;

-- Query 2: state-wise late share, delivery time and revenue share
WITH order_pay AS (
    SELECT order_id, SUM(payment_value) AS order_value
    FROM payment
    GROUP BY order_id
),
state_rev AS (
    SELECT c.customer_state, SUM(op.order_value) AS revenue
    FROM orders o
    JOIN customers c ON o.customer_id = c.customer_id
    LEFT JOIN order_pay op ON o.order_id = op.order_id
    GROUP BY c.customer_state
),
state_delivery AS (
    SELECT c.customer_state,
           COUNT(*) AS delivered_orders,
           COUNT(*) FILTER (WHERE o.order_delivered_customer_date::date > o.order_estimated_delivery_date::date) AS late_orders,
           AVG(EXTRACT(EPOCH FROM (o.order_delivered_customer_date - o.order_purchase_timestamp)) / 86400) AS avg_delivery_days
    FROM orders o
    JOIN customers c ON o.customer_id = c.customer_id
    WHERE o.order_status = 'delivered'
      AND o.order_delivered_customer_date IS NOT NULL
    GROUP BY c.customer_state
)
SELECT d.customer_state,
       d.delivered_orders,
       ROUND(100.0 * d.late_orders / d.delivered_orders, 1) AS late_pct,
       ROUND(d.avg_delivery_days::numeric, 1) AS avg_delivery_days,
       ROUND((100.0 * r.revenue / SUM(r.revenue) OVER ())::numeric, 1) AS revenue_share_pct
FROM state_delivery d
JOIN state_rev r ON d.customer_state = r.customer_state
ORDER BY revenue_share_pct DESC;

-- Query 3: review score by number of days late
WITH delivered AS (
    SELECT order_id,
           (order_delivered_customer_date::date - order_estimated_delivery_date::date) AS days_late
    FROM orders
    WHERE order_status = 'delivered'
      AND order_delivered_customer_date IS NOT NULL
),
joined AS (
    SELECT d.order_id, d.days_late, r.review_score
    FROM delivered d
    LEFT JOIN order_review r ON d.order_id = r.order_id
)
SELECT CASE WHEN days_late <= 0  THEN '1) on time or early'
            WHEN days_late <= 3  THEN '2) 1-3 days late'
            WHEN days_late <= 7  THEN '3) 4-7 days late'
            WHEN days_late <= 14 THEN '4) 8-14 days late'
            ELSE '5) 15+ days late' END AS lateness_bucket,
       COUNT(*) AS delivered_orders,
       COUNT(review_score) AS orders_with_review,
       ROUND(AVG(review_score)::numeric, 2) AS avg_review_score,
       ROUND(100.0 * COUNT(*) FILTER (WHERE review_score <= 2) / NULLIF(COUNT(review_score), 0), 1) AS pct_1_2_star
FROM joined
GROUP BY 1
ORDER BY 1;
/*Late deliveries are rare overall (6.8% of 96,470 delivered orders arrived after the estimated date) but concentrated: Nov 2017 and Feb-Mar 2018 hold 22% of delivered orders and 48% of all late orders (Mar 2018 alone: 19.0% late).
SP (37.5% of GMV) is late 4.5% of the time (8.8-day average delivery); RJ (13.4% of GMV) is late 12.1% (15.3 days) and BA 12.2% (19.3 days).
Lateness hurts reviews: average score 4.29 on time vs 3.29 for 1-3 days late and ~1.7 beyond 8 days. Late orders are ~7% of orders but ~32% of 1-2 star reviews; about two thirds of 1-2 star reviews still come from on-time orders (cause not in the data).
*/

-- ---------------------------------------------------------------------
-- TOPIC 4 | Categories and sellers: sales concentration and review risk
-- Business question: Which product categories and sellers drive Olist's sales, and which carry delivery or review risk?
-- Grain: item revenue = SUM(price), excludes freight; review and late metrics use delivered orders only
-- Insight:
--   Sales are spread out: the top category (health_beauty) is 9.3% of item revenue and the top 10 categories 62.4%; the top 10 sellers hold 13.1% (best seller 1.7%) across 3,095 sellers.
--   Review risk sits in office_furniture (avg 3.65, 21.8% 1-2 star; lateness does not explain it) and in bed_bath_table, the largest category (avg 4.01, about 1,400 low reviews).
--   Category late share ranges only 4.3-8.2% vs 2.8-21.4% across states: geography matters more than category.
-- Recommended action (hypothesis to test, not proven by this data):
--   Review product quality and listings in office_furniture and bed_bath_table.
--   Seller concentration is not a risk; manage sellers with a delivery scorecard instead (see Topic 7b, S1).
-- ---------------------------------------------------------------------

WITH cat AS (
    SELECT p.product_category_name_english AS category,
           COUNT(DISTINCT oi.order_id) AS n_orders,
           SUM(oi.price)               AS item_revenue
    FROM order_items oi
    JOIN products p ON oi.product_id = p.product_id
    GROUP BY p.product_category_name_english
),
ranked AS (
    SELECT category, n_orders, item_revenue,
           RANK() OVER (ORDER BY item_revenue DESC) AS revenue_rank,
           100.0 * item_revenue / SUM(item_revenue) OVER () AS share_pct,
           100.0 * SUM(item_revenue) OVER (ORDER BY item_revenue DESC) / SUM(item_revenue) OVER () AS cum_share_pct
    FROM cat
)
SELECT category, n_orders, ROUND(item_revenue::numeric, 2) AS item_revenue, revenue_rank,
       ROUND(share_pct::numeric, 1) AS share_pct, ROUND(cum_share_pct::numeric, 1) AS cum_share_pct
FROM ranked
WHERE revenue_rank <= 10
ORDER BY revenue_rank;

-- Query 2: review and late risk by category (500+ orders)
WITH order_cat AS (
    SELECT o.order_id,
           p.product_category_name_english AS category,
           (o.order_delivered_customer_date::date > o.order_estimated_delivery_date::date) AS is_late
    FROM orders o
    JOIN order_items oi ON o.order_id = oi.order_id AND oi.order_item_id = 1
    JOIN products p ON oi.product_id = p.product_id
    WHERE o.order_status = 'delivered' AND o.order_delivered_customer_date IS NOT NULL
)
SELECT oc.category,
       COUNT(*) AS delivered_orders,
       ROUND(AVG(r.review_score)::numeric, 2) AS avg_review,
       ROUND(100.0 * COUNT(*) FILTER (WHERE r.review_score <= 2) / NULLIF(COUNT(r.review_score), 0), 1) AS pct_1_2_star,
       ROUND(100.0 * COUNT(*) FILTER (WHERE oc.is_late) / COUNT(*), 1) AS late_pct
FROM order_cat oc
LEFT JOIN order_review r ON oc.order_id = r.order_id
GROUP BY oc.category
HAVING COUNT(*) >= 500
ORDER BY avg_review ASC;

--Query 3: sellers
WITH ord AS (
    SELECT order_id,
           (order_status = 'delivered' AND order_delivered_customer_date IS NOT NULL) AS is_delivered,
           (order_status = 'delivered' AND order_delivered_customer_date IS NOT NULL
            AND order_delivered_customer_date::date > order_estimated_delivery_date::date) AS is_late
    FROM orders
),
seller_order AS (
    SELECT seller_id, order_id, SUM(price) AS seller_revenue
    FROM order_items
    GROUP BY seller_id, order_id
),
seller_stats AS (
    SELECT so.seller_id,
           COUNT(*)                                            AS n_orders,
           SUM(so.seller_revenue)                              AS item_revenue,
           COUNT(*) FILTER (WHERE ord.is_delivered)            AS delivered_orders,
           COUNT(*) FILTER (WHERE ord.is_late)                 AS late_orders,
           AVG(r.review_score) FILTER (WHERE ord.is_delivered) AS avg_review
    FROM seller_order so
    JOIN ord ON so.order_id = ord.order_id
    LEFT JOIN order_review r ON so.order_id = r.order_id
    GROUP BY so.seller_id
),
ranked AS (
    SELECT *,
           RANK() OVER (ORDER BY item_revenue DESC) AS revenue_rank,
           100.0 * item_revenue / SUM(item_revenue) OVER () AS share_pct
    FROM seller_stats
)
SELECT s.seller_id, sl.seller_state, s.n_orders,
       ROUND(s.item_revenue::numeric, 2) AS item_revenue,
       ROUND(s.share_pct::numeric, 1) AS share_pct,
       ROUND(s.avg_review::numeric, 2) AS avg_review,
       ROUND(100.0 * s.late_orders / NULLIF(s.delivered_orders, 0), 1) AS late_pct
FROM ranked s
JOIN sellers sl ON s.seller_id = sl.seller_id
WHERE s.revenue_rank <= 10
ORDER BY s.revenue_rank;
/*Sales are spread out: the top category (health_beauty) is 9.3% of item revenue and the top 10 categories 62.4%; the top 10 sellers hold 13.1% (best seller 1.7%) across 3,095 sellers, and only 20% of sellers have 30+ orders.
Review risk sits in office_furniture (avg 3.65, 21.8% 1-2 star; lateness does not explain it) and in bed_bath_table, the largest category (avg 4.01, ~1,400 low reviews).
Category late share ranges only 4.3-8.2%, versus 2.8-21.4% across states: geography matters more than category.*/

-- Variations on Query 3 (they reuse its 'ranked' CTE, so replace the final SELECT of Query 3 with one of these):
/*
-- (a) total share of the top 10 sellers
SELECT ROUND(SUM(share_pct)::numeric, 1) AS top10_share FROM ranked WHERE revenue_rank <= 10;

-- (b) top 10 sellers vs the rest (sellers with 30+ orders)
SELECT CASE WHEN revenue_rank <= 10 THEN 'top 10 sellers' ELSE 'other sellers' END AS grp,
       COUNT(*) AS n_sellers,
       ROUND(100.0 * SUM(late_orders) / NULLIF(SUM(delivered_orders), 0), 1) AS late_pct,
       ROUND((PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY avg_review::double precision))::numeric, 2) AS median_seller_review
FROM ranked
WHERE n_orders >= 30
GROUP BY 1;

-- (c) validation: total by seller should equal total item revenue
SELECT ROUND(SUM(item_revenue)::numeric, 2) AS total_by_seller, COUNT(*) AS n_sellers FROM ranked;
*/

-- ---------------------------------------------------------------------
-- TOPIC 5 | Order funnel and payment mix
-- Business question: Where do orders drop off between purchase, approval, carrier handover and delivery, and how do customers pay?
-- Insight:
--   Funnel is healthy: 97.0% of eligible orders (99,435) reach delivery. The 2,961 lost orders split into shipped but never recorded as delivered 37%, unavailable 21%, canceled 21% and stuck at invoiced/processing 21%.
--   About 41% are lost before carrier handover (stock, dispatch) and 37% after it (logistics or tracking); the cause of cancellations is not in the data.
--   Payment mix: credit card is 78.3% of payment value and boleto 17.9% (Part C).
-- Recommended action (hypothesis to test, not proven by this data):
--   Chase shipped-but-never-delivered orders with carriers, and add a timeout rule for orders overdue for a long time (see G3 for the ageing).
-- ---------------------------------------------------------------------

--Q-A: Among orders whose estimated delivery date is before the end of the dataset, what share reach approval, carrier handover and delivery, and where is the biggest drop-off?
WITH eligible AS (
    SELECT order_approved_at, order_delivered_carrier_date, order_delivered_customer_date
    FROM orders
    WHERE order_estimated_delivery_date < (SELECT MAX(order_delivered_customer_date) FROM orders)
),
counts AS (
    SELECT COUNT(*) AS purchased,
           COUNT(order_approved_at) AS approved,
           COUNT(order_delivered_carrier_date) AS shipped,
           COUNT(order_delivered_customer_date) AS delivered
    FROM eligible
),
funnel AS (
    SELECT 1 AS step, 'purchased' AS stage, purchased AS n_orders FROM counts
    UNION ALL SELECT 2, 'approved', approved FROM counts
    UNION ALL SELECT 3, 'shipped to carrier', shipped FROM counts
    UNION ALL SELECT 4, 'delivered', delivered FROM counts
)
SELECT stage, n_orders,
       ROUND(100.0 * n_orders / FIRST_VALUE(n_orders) OVER (ORDER BY step), 2) AS pct_of_purchased,
       ROUND(100.0 * n_orders / LAG(n_orders) OVER (ORDER BY step), 2) AS pct_of_previous_stage,
       LAG(n_orders) OVER (ORDER BY step) - n_orders AS dropped_from_previous
FROM funnel
ORDER BY step;

SELECT order_status, COUNT(*) AS n_orders
FROM orders
WHERE order_estimated_delivery_date < (SELECT MAX(order_delivered_customer_date) FROM orders)
  AND order_delivered_customer_date IS NULL
GROUP BY order_status
ORDER BY n_orders DESC;

--Q-B: What share of orders and of payment value does each payment type account for, counting multi-payment orders once?
WITH pay_rank AS (
    SELECT order_id, payment_type,
           ROW_NUMBER() OVER (PARTITION BY order_id ORDER BY payment_value DESC, payment_sequential) AS rn
    FROM payment
),
by_orders AS (
    SELECT payment_type, COUNT(*) AS n_orders
    FROM pay_rank WHERE rn = 1
    GROUP BY payment_type
),
by_value AS (
    SELECT payment_type, SUM(payment_value) AS payment_value
    FROM payment
    GROUP BY payment_type
)
SELECT v.payment_type, o.n_orders,
       ROUND(100.0 * o.n_orders / SUM(o.n_orders) OVER (), 1) AS order_share_pct,
       ROUND(v.payment_value::numeric, 2) AS payment_value,
       ROUND((100.0 * v.payment_value / SUM(v.payment_value) OVER ())::numeric, 1) AS value_share_pct
FROM by_value v
LEFT JOIN by_orders o ON v.payment_type = o.payment_type
ORDER BY v.payment_value DESC;

--Order funnel is healthy: 97.0% of eligible orders (99,435) reach delivery. The 2,961 lost orders split into: shipped but never recorded as delivered 37% (1,107), unavailable 21% (609), canceled 21% (615) and stuck at invoiced/processing 21% (615). Roughly 41% are lost before carrier handover (stock, dispatch) and 37% after it (logistics or tracking); the cause of cancellations is not in the data.
SELECT CASE WHEN order_approved_at IS NULL THEN '1) not approved'
            WHEN order_delivered_carrier_date IS NULL THEN '2) approved, not handed to carrier'
            ELSE '3) handed to carrier, not delivered' END AS lost_at_stage,
       order_status,
       COUNT(*) AS n_orders
FROM orders
WHERE order_estimated_delivery_date < (SELECT MAX(order_delivered_customer_date) FROM orders)
  AND order_delivered_customer_date IS NULL
GROUP BY 1, 2
ORDER BY 1, n_orders DESC;

-- ---------------------------------------------------------------------
-- TOPIC 6 | Delivery depth
-- Business question: How overdue are undelivered orders, which routes are slowest, and how padded are delivery estimates?
-- Insight:
--   Part C checks: estimated delivery averages 23.7 days vs 12.1 days actual (about 11.6 days of buffer).
--   Cross-state orders take 15.1 days (8.0% late) vs 7.9 days (4.5% late) for same-state orders (order level; Part C item-level shows 14.6 vs 7.5 days).
--   The oldest shipped order is 727 days overdue, so there is no timeout for stuck orders
--   Slowest routes by late rate (100+ orders): SP -> AL (23.8% late, 25.0 days), MA -> SP (20.2% late, 16.1 days), and SP -> MA (19.1% late, 22.1 days); high-volume problem routes include SP -> RJ (8,188 orders, 14.1% late) and SP -> BA (2,313 orders, 12.8% late).
--   Overdue undelivered orders (2,961 total): shipped leads with 1,107 orders (median 254 days overdue), followed by canceled (615, median 237 days), unavailable (609, median 343 days), invoiced (314, median 316 days), and processing (301, median 366 days). Late delivered orders (6,534) have a median delay of 7.0 days (p90: 22.0 days, max: 188 days).
--   Recommended action (hypothesis to test, not proven by this data):
--   Test regional fulfilment hubs in the highest-volume late routes, and review how delivery estimates are set.
-- ---------------------------------------------------------------------

-- Q1: undelivered orders that are overdue, by status (days overdue as of the end of the dataset)
WITH ref AS (
    SELECT MAX(order_delivered_customer_date) AS end_ts FROM orders
)
SELECT o.order_status,
       COUNT(*) AS n_orders,
       ROUND((PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY (ref.end_ts::date - o.order_estimated_delivery_date::date)::double precision))::numeric, 0) AS median_days_overdue,
       MAX(ref.end_ts::date - o.order_estimated_delivery_date::date) AS max_days_overdue
FROM orders o
CROSS JOIN ref
WHERE o.order_delivered_customer_date IS NULL
  AND o.order_estimated_delivery_date < ref.end_ts
GROUP BY o.order_status
ORDER BY n_orders DESC;

-- Q2: distribution of days late for late orders
SELECT COUNT(*) AS late_orders,
       ROUND((PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY d))::numeric, 1) AS median_days_late,
       ROUND((PERCENTILE_CONT(0.9) WITHIN GROUP (ORDER BY d))::numeric, 1) AS p90_days_late,
       MAX(d) AS max_days_late
FROM (
    SELECT (order_delivered_customer_date::date - order_estimated_delivery_date::date)::double precision AS d
    FROM orders
    WHERE order_status = 'delivered'
      AND order_delivered_customer_date IS NOT NULL
      AND order_delivered_customer_date::date > order_estimated_delivery_date::date
) t;

-- Q3: seller-state to customer-state routes (100+ orders) with the highest late share and slowest delivery
WITH route_orders AS (
    SELECT DISTINCT o.order_id, s.seller_state, c.customer_state,
           o.order_purchase_timestamp, o.order_delivered_customer_date, o.order_estimated_delivery_date
    FROM orders o
    JOIN customers c ON o.customer_id = c.customer_id
    JOIN order_items oi ON o.order_id = oi.order_id
    JOIN sellers s ON oi.seller_id = s.seller_id
    WHERE o.order_status = 'delivered' AND o.order_delivered_customer_date IS NOT NULL
)
SELECT seller_state, customer_state,
       COUNT(*) AS delivered_orders,
       ROUND(100.0 * COUNT(*) FILTER (WHERE order_delivered_customer_date::date > order_estimated_delivery_date::date) / COUNT(*), 1) AS late_pct,
       ROUND(AVG(EXTRACT(EPOCH FROM (order_delivered_customer_date - order_purchase_timestamp)) / 86400)::numeric, 1) AS avg_delivery_days
FROM route_orders
GROUP BY seller_state, customer_state
HAVING COUNT(*) >= 100
ORDER BY late_pct DESC
LIMIT 15;

-- Q4: how much larger the estimate is than the actual delivery, by state
SELECT c.customer_state,
       COUNT(*) AS delivered_orders,
       ROUND(AVG(o.order_estimated_delivery_date::date - o.order_delivered_customer_date::date)::numeric, 1) AS avg_days_early,
       ROUND((PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY (o.order_estimated_delivery_date::date - o.order_delivered_customer_date::date)::double precision))::numeric, 1) AS median_days_early
FROM orders o
JOIN customers c ON o.customer_id = c.customer_id
WHERE o.order_status = 'delivered' AND o.order_delivered_customer_date IS NOT NULL
GROUP BY c.customer_state
ORDER BY avg_days_early DESC;

-- Q5: same-state vs cross-state delivery time (first item of each order)
SELECT (s.seller_state = c.customer_state) AS same_state,
       COUNT(*) AS delivered_orders,
       ROUND(AVG(EXTRACT(EPOCH FROM (o.order_delivered_customer_date - o.order_purchase_timestamp)) / 86400)::numeric, 1) AS avg_delivery_days,
       ROUND(100.0 * COUNT(*) FILTER (WHERE o.order_delivered_customer_date::date > o.order_estimated_delivery_date::date) / COUNT(*), 1) AS late_pct
FROM orders o
JOIN customers c ON o.customer_id = c.customer_id
JOIN order_items oi ON o.order_id = oi.order_id AND oi.order_item_id = 1
JOIN sellers s ON oi.seller_id = s.seller_id
WHERE o.order_status = 'delivered' AND o.order_delivered_customer_date IS NOT NULL
GROUP BY 1
ORDER BY 1;

-- ---------------------------------------------------------------------
-- TOPIC 7 | Repeat customers
-- Business question: How many customers buy more than once, and how much of GMV do they bring?
-- Grain: one row per customer (customer_unique_id), orders with a payment record
-- Insight:
--   Only 3.12% of customers (2,997 of 96,095) ordered more than once, accounting for 6.38% of orders (6,342) and 5.90% of GMV (R$944,023; R$314.99 GMV per customer vs R$161.82 for one-time buyers). 94.10% of GMV (R$15.06M) comes from one-time buyers.
--   Order distribution: 96.88% (93,098) placed 1 order, 2.86% (2,745) placed 2 orders, 0.21% (203) placed 3 orders, and 0.05% (49) placed 4+ orders.
--   Of the 2,997 repeat customers, 2,149 (71.7%) returned on a later day while 848 (28.3%) placed all their orders on the same day.
-- Recommended action (hypothesis to test, not proven by this data):
--   Trigger a post-delivery offer to one-time big spenders and A/B test it before scaling.
-- ---------------------------------------------------------------------

-- Business question: How many customers buy more than once, and how much of GMV do they bring?
-- Grain: one row per customer (customer_unique_id), orders with a payment record (99,440)
-- Repeat customer = 2+ orders in the dataset window (includes same-day repeats, see Q18c)
-- Limitation: late-joining customers had less time to repeat (see churn analysis for a fair window)
--Q18a: one-time vs repeat
WITH order_pay AS (
    SELECT order_id, SUM(payment_value) AS order_value
    FROM payment
    GROUP BY order_id
),
cust AS (
    SELECT c.customer_unique_id,
           COUNT(*) AS n_orders,
           SUM(op.order_value) AS gmv
    FROM orders o
    JOIN customers c ON o.customer_id = c.customer_id
    JOIN order_pay op ON o.order_id = op.order_id
    GROUP BY c.customer_unique_id
)
SELECT CASE WHEN n_orders = 1 THEN 'one-time' ELSE 'repeat (2+ orders)' END AS customer_type,
       COUNT(*) AS customers,
       ROUND(100.0 * COUNT(*) / SUM(COUNT(*)) OVER (), 2) AS customer_share_pct,
       SUM(n_orders) AS orders,
       ROUND(100.0 * SUM(n_orders) / SUM(SUM(n_orders)) OVER (), 2) AS order_share_pct,
       ROUND(SUM(gmv)::numeric, 2) AS gmv,
       ROUND((100.0 * SUM(gmv) / SUM(SUM(gmv)) OVER ())::numeric, 2) AS gmv_share_pct,
       ROUND((SUM(gmv) / COUNT(*))::numeric, 2) AS gmv_per_customer,
       ROUND((SUM(gmv) / SUM(n_orders))::numeric, 2) AS aov
FROM cust
GROUP BY 1
ORDER BY 1;

-- Q18b: number of orders per customer
WITH order_pay AS (
    SELECT order_id, SUM(payment_value) AS order_value FROM payment GROUP BY order_id
),
cust AS (
    SELECT c.customer_unique_id, COUNT(*) AS n_orders
    FROM orders o
    JOIN customers c ON o.customer_id = c.customer_id
    JOIN order_pay op ON o.order_id = op.order_id
    GROUP BY c.customer_unique_id
)
SELECT CASE WHEN n_orders >= 4 THEN '4+' ELSE n_orders::text END AS orders_per_customer,
       COUNT(*) AS customers,
       ROUND(100.0 * COUNT(*) / SUM(COUNT(*)) OVER (), 2) AS customer_share_pct
FROM cust
GROUP BY 1
ORDER BY 1;

-- Q18c: same-day repeats vs customers who return on a later day
WITH cust_days AS (
    SELECT c.customer_unique_id,
           COUNT(*) AS n_orders,
           COUNT(DISTINCT o.order_purchase_timestamp::date) AS n_days
    FROM orders o
    JOIN customers c ON o.customer_id = c.customer_id
    JOIN (SELECT DISTINCT order_id FROM payment) p ON o.order_id = p.order_id
    GROUP BY c.customer_unique_id
)
SELECT COUNT(*) FILTER (WHERE n_orders >= 2) AS repeat_customers,
       COUNT(*) FILTER (WHERE n_days >= 2)  AS returned_on_a_later_day,
       COUNT(*) FILTER (WHERE n_orders >= 2 AND n_days = 1) AS same_day_only
FROM cust_days;

-- ---------------------------------------------------------------------
-- TOPIC 7b | Category and seller depth
-- Business question: Which categories carry high freight, which grew most, and which sellers are weak on both reviews and lateness?
-- Insight:
--   Highest freight share of the bill (C1, 500+ items): electronics leads at 22.5% (avg price R$57.91, freight R$16.83), followed by furniture_living_room (20.7%), office_furniture (20.0%), and food (19.8%); watches_gifts has the lowest share at 7.7% (avg price R$201.14).
--   Category growth Jan–Aug 2018 vs Jan–Aug 2017 (C2): health_beauty added the most revenue (+R$524K, +211%), followed by watches_gifts (+R$499K, +237%), sports_leisure (+R$305K, +134%), and computers_accessories (+R$284K, +128%). Growth across top categories is overwhelmingly volume-driven (e.g., health_beauty +R$538K volume vs -R$14K price effect; watches_gifts +R$690K volume vs -R$191K price effect), with housewares (+R$81K price effect) and furniture_decor (+R$55K) being notable exceptions.
--   Problem sellers (S1, worst 20% on both review and lateness among 100+ delivered orders): 16 sellers flagged (14 in SP, 1 in PR, 1 in RJ). Highest-revenue problem sellers include 4a3ca9315b744ce9f8e9374361493884 (SP, 1,772 orders, R$196.9K, 3.85 review, 9.7% late), 8160255418d5aaa7dbdc9f4c64ebda44 (SP, 380 orders, 3.95 review, 13.7% late), and 2eb70248d66e0e3ef83659f71b244378 (SP, 187 orders, 2.79 review, 11.2% late); worst review is 1ca7077d890b907f89be8c954a02686a (2.39 review, 16.7% late).(date-based, order level: differs slightly from the dashboard's seller late %)
--   Power BI Seller Quality page: the 10 sellers with the highest late rate (100+ delivered items) are late about 17-25% of the time.
-- Recommended action (hypothesis to test, not proven by this data):
--   Introduce a seller delivery scorecard with a late-rate limit, and review sellers above it first.
-- ---------------------------------------------------------------------

-- C1: freight share of the bill by category (500+ items)
SELECT p.product_category_name_english AS category,
       COUNT(*) AS items_sold,
       ROUND(AVG(oi.price)::numeric, 2) AS avg_price,
       ROUND(AVG(oi.freight_value)::numeric, 2) AS avg_freight,
       ROUND((100.0 * SUM(oi.freight_value) / SUM(oi.price + oi.freight_value))::numeric, 1) AS freight_pct
FROM order_items oi
JOIN products p ON oi.product_id = p.product_id
GROUP BY p.product_category_name_english
HAVING COUNT(*) >= 500
ORDER BY freight_pct DESC;

-- C2: category growth Jan-Aug 2018 vs Jan-Aug 2017, split into volume effect and price effect
WITH cat_period AS (
    SELECT p.product_category_name_english AS category,
           CASE WHEN o.order_purchase_timestamp < DATE '2018-01-01' THEN 'y2017' ELSE 'y2018' END AS period,
           COUNT(*) AS items,
           SUM(oi.price) AS item_revenue
    FROM order_items oi
    JOIN orders o ON oi.order_id = o.order_id
    JOIN products p ON oi.product_id = p.product_id
    WHERE (o.order_purchase_timestamp >= DATE '2017-01-01' AND o.order_purchase_timestamp < DATE '2017-09-01')
       OR (o.order_purchase_timestamp >= DATE '2018-01-01' AND o.order_purchase_timestamp < DATE '2018-09-01')
    GROUP BY 1, 2
),
wide AS (
    SELECT category,
           SUM(items) FILTER (WHERE period = 'y2017') AS q0,
           SUM(items) FILTER (WHERE period = 'y2018') AS q1,
           SUM(item_revenue) FILTER (WHERE period = 'y2017') AS r0,
           SUM(item_revenue) FILTER (WHERE period = 'y2018') AS r1
    FROM cat_period
    GROUP BY category
)
SELECT category,
       ROUND(r0::numeric, 0) AS rev_2017,
       ROUND(r1::numeric, 0) AS rev_2018,
       ROUND((100.0 * (r1 - r0) / r0)::numeric, 0) AS rev_growth_pct,
       ROUND(((q1 - q0) * (r0 / q0))::numeric, 0) AS volume_effect,
       ROUND((q1 * (r1 / q1 - r0 / q0))::numeric, 0) AS price_effect
FROM wide
WHERE q0 >= 200 AND q1 > 0
ORDER BY r1 - r0 DESC;

/*Validation: remove the WHERE q0 >= 200 filter and compare SUM(r0) and SUM(r1) with this query:
SELECT CASE WHEN o.order_purchase_timestamp < DATE '2018-01-01' THEN '2017 Jan-Aug' ELSE '2018 Jan-Aug' END AS period,
       COUNT(*) AS items, ROUND(SUM(oi.price)::numeric, 2) AS item_revenue
FROM order_items oi JOIN orders o ON oi.order_id = o.order_id
WHERE (o.order_purchase_timestamp >= DATE '2017-01-01' AND o.order_purchase_timestamp < DATE '2017-09-01')
   OR (o.order_purchase_timestamp >= DATE '2018-01-01' AND o.order_purchase_timestamp < DATE '2018-09-01')
GROUP BY 1;*/

-- S1: problem sellers (worst 20% on both review and late share, 100+ delivered orders)
WITH ord AS (
    SELECT order_id,
           (order_delivered_customer_date::date > order_estimated_delivery_date::date) AS is_late
    FROM orders
    WHERE order_status = 'delivered' AND order_delivered_customer_date IS NOT NULL
),
seller_order AS (
    SELECT seller_id, order_id, SUM(price) AS seller_revenue
    FROM order_items
    GROUP BY seller_id, order_id
),
seller_stats AS (
    SELECT so.seller_id,
           COUNT(*) AS delivered_orders,
           SUM(so.seller_revenue) AS item_revenue,
           AVG(r.review_score) AS avg_review,
           100.0 * COUNT(*) FILTER (WHERE ord.is_late) / COUNT(*) AS late_pct
    FROM seller_order so
    JOIN ord ON so.order_id = ord.order_id
    LEFT JOIN order_review r ON so.order_id = r.order_id
    GROUP BY so.seller_id
    HAVING COUNT(*) >= 100
),
flagged AS (
    SELECT *,
           PERCENT_RANK() OVER (ORDER BY avg_review ASC) AS review_pr,
           PERCENT_RANK() OVER (ORDER BY late_pct DESC) AS late_pr
    FROM seller_stats
)
SELECT f.seller_id, sl.seller_state, f.delivered_orders,
       ROUND(f.item_revenue::numeric, 0) AS item_revenue,
       ROUND(f.avg_review::numeric, 2) AS avg_review,
       ROUND(f.late_pct::numeric, 1) AS late_pct
FROM flagged f
JOIN sellers sl ON f.seller_id = sl.seller_id
WHERE f.review_pr <= 0.2 AND f.late_pr <= 0.2
ORDER BY f.item_revenue DESC;

-- ---------------------------------------------------------------------
-- TOPIC 8 | Churn, cohorts and customer value
-- Business question: How many customers come back within 281 days, how does retention look by cohort, and how concentrated is customer value?
-- Insight:
--   Python analysis (Q19): return rate within 281 days is 2.62% (churn 97.38%) among customers with enough time to return.
--   Monthly cohort retention (Q20, Jan 2017–May 2018 cohorts): Month-1 retention stays consistently low between 0.23% and 0.69% (peaking at 0.69% in Aug 2017 and Oct 2017, and 0.68% in Sep 2017), then settles around 0.05%–0.53% in months 2–12 rather than rebounding.
--   Customer value concentration (Q21): the top 10% of spenders (Decile 1, 9,610 customers) generate R$6.17M (38.5% of total GMV), the top 20% generate 53.8% (R$8.61M), and the top 30% generate 64.9% (R$10.38M), while the bottom 50% (Deciles 6–10) contribute only 19.2%.
-- Recommended action (hypothesis to test, not proven by this data):
--   Time retention messages around the typical gap between first and second orders (see the gap analysis in the notebook).
-- ---------------------------------------------------------------------

-- Q19: churn using the 281-day rule from the Python analysis
WITH cust_orders AS (
    SELECT c.customer_unique_id, o.order_purchase_timestamp AS ts
    FROM orders o
    JOIN customers c ON o.customer_id = c.customer_id
),
first_order AS (
    SELECT customer_unique_id, MIN(ts) AS first_ts
    FROM cust_orders
    GROUP BY customer_unique_id
),
eligible AS (
    SELECT customer_unique_id, first_ts
    FROM first_order
    WHERE first_ts <= (SELECT MAX(ts) FROM cust_orders) - INTERVAL '281 days'
),
returned AS (
    SELECT DISTINCT e.customer_unique_id
    FROM eligible e
    JOIN cust_orders co ON co.customer_unique_id = e.customer_unique_id
    WHERE FLOOR(EXTRACT(EPOCH FROM (co.ts - e.first_ts)) / 86400) BETWEEN 1 AND 281
)
SELECT COUNT(*) AS eligible_customers,
       COUNT(r.customer_unique_id) AS returned_customers,
       ROUND(100.0 * COUNT(r.customer_unique_id) / COUNT(*), 2) AS return_rate_pct
FROM eligible e
LEFT JOIN returned r ON e.customer_unique_id = r.customer_unique_id;

-- Q20: cohort retention in long format (used for the Power BI cohort view)
WITH cust_orders AS (
    SELECT c.customer_unique_id, DATE_TRUNC('month', o.order_purchase_timestamp) AS order_month
    FROM orders o
    JOIN customers c ON o.customer_id = c.customer_id
),
cohort AS (
    SELECT customer_unique_id, MIN(order_month) AS cohort_month
    FROM cust_orders
    GROUP BY customer_unique_id
),
activity AS (
    SELECT ch.cohort_month,
           ((EXTRACT(YEAR FROM co.order_month) - EXTRACT(YEAR FROM ch.cohort_month)) * 12
            + (EXTRACT(MONTH FROM co.order_month) - EXTRACT(MONTH FROM ch.cohort_month)))::int AS month_index,
           co.customer_unique_id
    FROM cust_orders co
    JOIN cohort ch ON co.customer_unique_id = ch.customer_unique_id
),
cohort_counts AS (
    SELECT cohort_month, month_index, COUNT(DISTINCT customer_unique_id) AS customers
    FROM activity
    GROUP BY cohort_month, month_index
)
SELECT c.cohort_month, c.month_index, c.customers,
       ROUND(100.0 * c.customers / s.cohort_size, 2) AS retention_pct
FROM cohort_counts c
JOIN (SELECT cohort_month, customers AS cohort_size FROM cohort_counts WHERE month_index = 0) s
  ON c.cohort_month = s.cohort_month
WHERE c.cohort_month BETWEEN DATE '2017-01-01' AND DATE '2018-05-01'
  AND c.month_index BETWEEN 1 AND 12
ORDER BY c.cohort_month, c.month_index;

-- Q21: GMV share by customer decile; RFM segment GMV is in the validation block below
WITH cust_value AS (
    SELECT c.customer_unique_id, SUM(op.order_value) AS clv
    FROM orders o
    JOIN customers c ON o.customer_id = c.customer_id
    JOIN (SELECT order_id, SUM(payment_value) AS order_value FROM payment GROUP BY order_id) op
      ON o.order_id = op.order_id
    GROUP BY c.customer_unique_id
),
deciles AS (
    SELECT customer_unique_id, clv, NTILE(10) OVER (ORDER BY clv DESC) AS decile
    FROM cust_value
)
SELECT decile,
       COUNT(*) AS customers,
       ROUND(SUM(clv)::numeric, 0) AS gmv,
       ROUND((100.0 * SUM(clv) / SUM(SUM(clv)) OVER ())::numeric, 1) AS share_pct
FROM deciles
GROUP BY decile
ORDER BY decile;

/*Validation: customers should sum to 96,095 and GMV to 16,008,872 (decile 1 = top 10% spenders). Second query, RFM segment GMV (from the rfm table):
SELECT segment,
       COUNT(*) AS customers,
       ROUND(SUM(monetary)::numeric, 0) AS gmv,
       ROUND((100.0 * SUM(monetary) / SUM(SUM(monetary)) OVER ())::numeric, 1) AS gmv_share_pct,
       ROUND(AVG(monetary)::numeric, 2) AS avg_clv,
       ROUND((PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY monetary))::numeric, 2) AS median_clv
FROM rfm
GROUP BY segment
ORDER BY gmv DESC;*/

-- ---------------------------------------------------------------------
-- TOPIC 9 | Installments and review coverage
-- Business question: How do installments relate to order value, and how complete is the review data?
-- Insight:
--   Review coverage: 646 of 96,470 delivered orders (0.67%) have no review.
--   Installment distribution among credit-card orders (Q23, 76,505 orders): 1 installment is the largest bucket at 33.1% (25,335 orders, AOV R$101.43, median R$72.14), followed by 2–3 installments at 29.8% (22,792 orders, AOV R$136.10), 4–6 at 21.2% (16,205 orders, AOV R$182.68), 7–10 at 15.5% (11,832 orders, AOV R$336.49), and 11+ at 0.4% (341 orders, AOV R$360.37, median R$216.05). AOV rises steadily with installment count (3.55x from 1 to 11+ installments).
--   Recommended action (hypothesis to test, not proven by this data):
--   Check whether installment-heavy orders pay more than the item total (see Topic 0, Q3) before offering installment promotions.
-- ---------------------------------------------------------------------

-- Q23: orders and order value by installment bucket (orders paid by card only)
WITH order_pay AS (
    SELECT order_id,
           SUM(payment_value) AS order_value,
           MAX(payment_installments) AS max_installments,
           BOOL_OR(payment_type = 'credit_card') AS has_card
    FROM payment
    GROUP BY order_id
)
SELECT CASE WHEN max_installments <= 1 THEN '1'
            WHEN max_installments <= 3 THEN '2-3'
            WHEN max_installments <= 6 THEN '4-6'
            WHEN max_installments <= 10 THEN '7-10'
            ELSE '11+' END AS installment_bucket,
       COUNT(*) AS n_orders,
       ROUND(100.0 * COUNT(*) / SUM(COUNT(*)) OVER (), 1) AS order_share_pct,
       ROUND(AVG(order_value)::numeric, 2) AS aov,
       ROUND((PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY order_value))::numeric, 2) AS median_order_value
FROM order_pay
WHERE has_card
GROUP BY 1
ORDER BY MIN(max_installments);

-- Q24: review coverage and how long customers take to answer
SELECT COUNT(*) AS delivered_orders,
       COUNT(*) FILTER (WHERE r.order_id IS NULL) AS orders_without_review,
       ROUND(100.0 * COUNT(*) FILTER (WHERE r.order_id IS NULL) / COUNT(*), 2) AS pct_without_review
FROM orders o
LEFT JOIN order_review r ON o.order_id = r.order_id
WHERE o.order_status = 'delivered' AND o.order_delivered_customer_date IS NOT NULL;

/*Validation: 96,470 delivered orders and 646 without a review (0.67%); this matches the 95,824 reviewed orders in Topic 3. Second query:
SELECT COUNT(*) AS reviews,
       ROUND((PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY (EXTRACT(EPOCH FROM (review_answer_timestamp - review_creation_date)) / 86400)::double precision))::numeric, 1) AS median_days_to_answer,
       ROUND((PERCENTILE_CONT(0.9) WITHIN GROUP (ORDER BY (EXTRACT(EPOCH FROM (review_answer_timestamp - review_creation_date)) / 86400)::double precision))::numeric, 1) AS p90_days_to_answer
FROM reviews
WHERE review_answer_timestamp >= review_creation_date;*/

-- ---------------------------------------------------------------------
-- SUPPLEMENTARY QUERIES (G1 to G5)
-- ---------------------------------------------------------------------
--G1: City-wise GMV (top 15)
WITH order_pay AS (
    SELECT order_id, SUM(payment_value) AS order_value FROM payment GROUP BY order_id
)
SELECT c.customer_city, c.customer_state,
       COUNT(*) AS n_orders,
       ROUND(SUM(op.order_value)::numeric, 2) AS gmv,
       ROUND((100.0 * SUM(op.order_value) / SUM(SUM(op.order_value)) OVER ())::numeric, 1) AS share_pct
FROM orders o
JOIN customers c ON o.customer_id = c.customer_id
LEFT JOIN order_pay op ON o.order_id = op.order_id
GROUP BY c.customer_city, c.customer_state
ORDER BY gmv DESC NULLS LAST
LIMIT 15;

-- G2: funnel by month
SELECT DATE_TRUNC('month', order_purchase_timestamp) AS month,
       COUNT(*) AS eligible_orders,
       ROUND(100.0 * COUNT(order_approved_at) / COUNT(*), 2) AS approved_pct,
       ROUND(100.0 * COUNT(order_delivered_carrier_date) / COUNT(*), 2) AS shipped_pct,
       ROUND(100.0 * COUNT(order_delivered_customer_date) / COUNT(*), 2) AS delivered_pct
FROM orders
WHERE order_estimated_delivery_date < (SELECT MAX(order_delivered_customer_date) FROM orders)
GROUP BY 1
HAVING COUNT(*) >= 100
ORDER BY 1;

-- G3: ageing of undelivered orders
WITH ref AS (SELECT MAX(order_delivered_customer_date) AS end_ts FROM orders)
SELECT order_status,
       CASE WHEN d <= 30  THEN '1) 0-30 days overdue'
            WHEN d <= 90  THEN '2) 31-90 days'
            WHEN d <= 180 THEN '3) 91-180 days'
            ELSE '4) 181+ days' END AS ageing_bucket,
       COUNT(*) AS n_orders
FROM (
    SELECT o.order_status, (ref.end_ts::date - o.order_estimated_delivery_date::date) AS d
    FROM orders o CROSS JOIN ref
    WHERE o.order_delivered_customer_date IS NULL
      AND o.order_estimated_delivery_date < ref.end_ts
) t
GROUP BY 1, 2
ORDER BY 1, 2;

-- G4: how much larger the estimate is than the actual delivery, by category
SELECT p.product_category_name_english AS category,
       COUNT(*) AS delivered_orders,
       ROUND(AVG(o.order_estimated_delivery_date::date - o.order_delivered_customer_date::date)::numeric, 1) AS avg_days_early
FROM orders o
JOIN order_items oi ON o.order_id = oi.order_id AND oi.order_item_id = 1
JOIN products p ON oi.product_id = p.product_id
WHERE o.order_status = 'delivered' AND o.order_delivered_customer_date IS NOT NULL
GROUP BY 1
HAVING COUNT(*) >= 500
ORDER BY avg_days_early DESC;

-- G5: GMV by order status (puts a number on the 'GMV is gross' caveat)
WITH order_pay AS (
    SELECT order_id, SUM(payment_value) AS order_value FROM payment GROUP BY order_id
)
SELECT o.order_status,
       COUNT(*) AS n_orders,
       ROUND(SUM(op.order_value)::numeric, 2) AS gmv,
       ROUND((100.0 * SUM(op.order_value) / SUM(SUM(op.order_value)) OVER ())::numeric, 2) AS gmv_share_pct
FROM orders o
LEFT JOIN order_pay op ON o.order_id = op.order_id
GROUP BY o.order_status
ORDER BY gmv DESC NULLS LAST;

-- #####################################################################
-- PART C | POWER BI RECONCILIATION
-- Every card and chart in the dashboard was checked against one of these queries.
--
-- NOTE on late delivery: queries below compare full timestamps (delivered > estimated).
-- The estimated date has no time of day, so an order delivered on the estimated date in the afternoon
-- counts as late here but as on time in Topic 3 (which compares calendar dates, 6.8% late).
-- Pick one definition for the final report and use it everywhere; the DAX measures must match it.
-- #####################################################################

-- C1. Review rows vs distinct orders in the order_review view (should be equal)
SELECT COUNT(*), COUNT(DISTINCT order_id) FROM order_review;

-- C2. Review rows vs distinct orders in the raw reviews table (more rows than orders)
SELECT COUNT(*), COUNT(DISTINCT order_id) FROM reviews;

-- C3. Distinct order statuses
SELECT DISTINCT order_status FROM orders;

-- C4. GMV by order status (delivered is 96.34%, everything else is the 3.66% 'locked' GMV)
SELECT o.order_status,
       ROUND(SUM(m.pay_total)::numeric, 0) AS gmv,
       ROUND((SUM(m.pay_total) * 100.0 / SUM(SUM(m.pay_total)) OVER ())::numeric, 2) AS pct
FROM order_money m
JOIN orders o USING (order_id)
GROUP BY o.order_status
ORDER BY gmv DESC;

-- C5. Late %: delivered orders, anomalies excluded (timestamp comparison)
SELECT
  COUNT(*) AS delivered_valid,
  COUNT(*) FILTER (WHERE order_delivered_customer_date > order_estimated_delivery_date) AS late_orders,
  ROUND(100.0 * COUNT(*) FILTER (WHERE order_delivered_customer_date > order_estimated_delivery_date) / COUNT(*), 2) AS late_pct
FROM orders
WHERE order_status = 'delivered'
  AND order_delivered_customer_date IS NOT NULL
  AND is_data_anomaly = FALSE;

-- C6. Repeat customers: unique customers with 2+ orders
SELECT
  COUNT(*) AS unique_customers,
  COUNT(*) FILTER (WHERE n >= 2) AS repeat_customers,
  ROUND(100.0 * COUNT(*) FILTER (WHERE n >= 2) / COUNT(*), 2) AS repeat_pct
FROM (
  SELECT c.customer_unique_id, COUNT(*) AS n
  FROM orders o
  JOIN customers c USING (customer_id)
  GROUP BY 1
) t;

-- C7. RFM segments: customers and GMV share
SELECT segment,
       COUNT(*) AS customers,
       ROUND(SUM(monetary)::numeric, 0) AS gmv,
       ROUND((100 * SUM(monetary) / SUM(SUM(monetary)) OVER ())::numeric, 1) AS gmv_pct
FROM rfm
GROUP BY segment
ORDER BY gmv DESC;

-- C8. One-time vs repeat: customers and GMV
SELECT frequency = 1 AS one_time, COUNT(*) AS customers, ROUND(SUM(monetary)::numeric, 0) AS gmv
FROM rfm GROUP BY 1;

-- C9. Cohort table loaded into Power BI (customer, first-order month, order count)
SELECT c.customer_unique_id,
       DATE_TRUNC('month', MIN(o.order_purchase_timestamp))::date AS cohort_month,
       COUNT(DISTINCT o.order_id) AS orders
FROM orders o
JOIN customers c USING (customer_id)
GROUP BY 1;

-- C10. Average delivery days vs average estimated days (ETA buffer)
SELECT
  ROUND(AVG(delivery_days)::numeric, 2) AS avg_delivery_days,
  ROUND(AVG(EXTRACT(EPOCH FROM (order_estimated_delivery_date - order_purchase_timestamp)) / 86400)::numeric, 2) AS avg_estimated_days
FROM orders
WHERE order_status = 'delivered'
  AND order_delivered_customer_date IS NOT NULL
  AND is_data_anomaly = FALSE;

-- C11. Average review by lateness bucket (timestamp comparison)
SELECT
  CASE
    WHEN o.order_delivered_customer_date <= o.order_estimated_delivery_date THEN '1 On time'
    WHEN o.order_delivered_customer_date - o.order_estimated_delivery_date <= INTERVAL '3 days' THEN '2 Late up to 3 days'
    WHEN o.order_delivered_customer_date - o.order_estimated_delivery_date <= INTERVAL '7 days' THEN '3 Late 3 to 7 days'
    ELSE '4 Late 7+ days'
  END AS bucket,
  COUNT(*) AS orders,
  ROUND(AVG(r.review_score)::numeric, 2) AS avg_review
FROM orders o
JOIN order_review r USING (order_id)
WHERE o.order_status = 'delivered'
  AND o.order_delivered_customer_date IS NOT NULL
  AND o.is_data_anomaly = FALSE
GROUP BY 1
ORDER BY 1;

-- C12. Top 10 states by late % (300+ delivered orders)
SELECT c.customer_state,
       COUNT(*) AS delivered_valid,
       ROUND(100.0 * COUNT(*) FILTER (WHERE o.order_delivered_customer_date > o.order_estimated_delivery_date) / COUNT(*), 2) AS late_pct
FROM orders o
JOIN customers c USING (customer_id)
WHERE o.order_status = 'delivered'
  AND o.order_delivered_customer_date IS NOT NULL
  AND o.is_data_anomaly = FALSE
GROUP BY 1
HAVING COUNT(*) >= 300
ORDER BY late_pct DESC
LIMIT 10;

-- C13. Top 10 cities by late orders and their share of all late orders
SELECT c.customer_city,
       COUNT(*) FILTER (WHERE o.order_delivered_customer_date > o.order_estimated_delivery_date) AS late_orders,
       ROUND(100.0 * COUNT(*) FILTER (WHERE o.order_delivered_customer_date > o.order_estimated_delivery_date)
             / SUM(COUNT(*) FILTER (WHERE o.order_delivered_customer_date > o.order_estimated_delivery_date)) OVER (), 2) AS share_of_all_late
FROM orders o
JOIN customers c USING (customer_id)
WHERE o.order_status = 'delivered'
  AND o.order_delivered_customer_date IS NOT NULL
  AND o.is_data_anomaly = FALSE
GROUP BY 1
ORDER BY late_orders DESC
LIMIT 10;

-- C14. Average delivery days: same-state vs cross-state (item level)
SELECT CASE WHEN s.seller_state = c.customer_state THEN 'Same state' ELSE 'Cross state' END AS route,
       COUNT(*) AS items,
       ROUND(AVG(o.delivery_days)::numeric, 2) AS avg_days
FROM order_items i
JOIN orders o USING (order_id)
JOIN customers c USING (customer_id)
JOIN sellers s USING (seller_id)
WHERE o.order_status = 'delivered'
  AND o.order_delivered_customer_date IS NOT NULL
  AND o.is_data_anomaly = FALSE
GROUP BY 1;

-- C15. Seller KPIs: active sellers, item sales, freight share
SELECT COUNT(DISTINCT seller_id) AS active_sellers,
       ROUND(SUM(price)::numeric, 0) AS item_sales,
       ROUND(SUM(freight_value)::numeric, 0) AS freight,
       ROUND((100 * SUM(freight_value) / SUM(price))::numeric, 2) AS freight_pct
FROM order_items;

-- C16. Top 10 sellers' share of item sales
WITH s AS (
  SELECT seller_id, SUM(price) AS sales
  FROM order_items GROUP BY 1 ORDER BY 2 DESC LIMIT 10
)
SELECT ROUND((100 * SUM(sales) / (SELECT SUM(price) FROM order_items))::numeric, 2) AS top10_share
FROM s;

-- C17. Payment mix by value
SELECT payment_type,
       ROUND(SUM(payment_value)::numeric, 0) AS value,
       ROUND((100 * SUM(payment_value) / SUM(SUM(payment_value)) OVER ())::numeric, 1) AS pct
FROM payment GROUP BY 1 ORDER BY 2 DESC;

-- C18. Top 10 categories by item sales
SELECT p.product_category_name_english AS category,
       ROUND(SUM(i.price)::numeric, 0) AS item_sales
FROM order_items i
JOIN products p USING (product_id)
GROUP BY 1
ORDER BY 2 DESC
LIMIT 10;

-- C19. Top 10 states by freight % of item sales (300+ items)
SELECT c.customer_state,
       COUNT(*) AS items,
       COUNT(DISTINCT o.order_id) AS orders,
       ROUND((100 * SUM(i.freight_value) / SUM(i.price))::numeric, 1) AS freight_pct
FROM order_items i
JOIN orders o USING (order_id)
JOIN customers c USING (customer_id)
GROUP BY 1
HAVING COUNT(*) >= 300
ORDER BY freight_pct DESC
LIMIT 10;

-- C20. Top 10 sellers by item sales
SELECT seller_id, ROUND(SUM(price)::numeric, 0) AS item_sales
FROM order_items
GROUP BY 1
ORDER BY 2 DESC
LIMIT 10;

-- C21. Seller late % and average review, top 10 (100+ delivered items)
SELECT i.seller_id,
       COUNT(*) AS delivered_items,
       ROUND(100.0 * COUNT(*) FILTER (WHERE o.order_delivered_customer_date > o.order_estimated_delivery_date) / COUNT(*), 1) AS late_pct,
       ROUND(AVG(r.review_score)::numeric, 2) AS avg_review
FROM order_items i
JOIN orders o USING (order_id)
LEFT JOIN order_review r USING (order_id)
WHERE o.order_status = 'delivered'
  AND o.order_delivered_customer_date IS NOT NULL
  AND o.is_data_anomaly = FALSE
GROUP BY 1
HAVING COUNT(*) >= 100
ORDER BY late_pct DESC
LIMIT 10;

-- C22. Share of sellers by state
SELECT seller_state, COUNT(*) AS sellers,
       ROUND(100.0 * COUNT(*) / SUM(COUNT(*)) OVER (), 1) AS pct
FROM sellers GROUP BY 1 ORDER BY 2 DESC LIMIT 5;

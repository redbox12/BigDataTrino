-- шаг 2: из звезды в 6 витрин в clickhouse (база reports)

CREATE SCHEMA IF NOT EXISTS clickhouse.reports;

-- 1. витрина продаж по продуктам
DROP TABLE IF EXISTS clickhouse.reports.mart_product_sales;
CREATE TABLE clickhouse.reports.mart_product_sales (
    product_id        bigint NOT NULL,
    product_name      varchar,
    category          varchar,
    brand             varchar,
    orders_cnt        bigint,
    total_quantity    bigint,
    revenue           decimal(18, 2),
    avg_rating        decimal(4, 2),
    reviews           integer,
    quantity_rank     bigint,
    category_revenue  decimal(18, 2)
) WITH (engine = 'MergeTree', order_by = ARRAY['product_id']);

INSERT INTO clickhouse.reports.mart_product_sales
SELECT p.product_id, p.product_name, p.category, p.brand,
       count(*),
       sum(f.sale_quantity),
       sum(f.sale_total_price),
       p.rating,
       p.reviews,
       rank() OVER (ORDER BY sum(f.sale_quantity) DESC),
       sum(sum(f.sale_total_price)) OVER (PARTITION BY p.category)
FROM clickhouse.dwh.fact_sales f
JOIN clickhouse.dwh.dim_product p ON p.product_id = f.product_id
GROUP BY p.product_id, p.product_name, p.category, p.brand, p.rating, p.reviews;

-- 2. витрина продаж по клиентам
DROP TABLE IF EXISTS clickhouse.reports.mart_customer_sales;
CREATE TABLE clickhouse.reports.mart_customer_sales (
    customer_id        bigint NOT NULL,
    first_name         varchar,
    last_name          varchar,
    email              varchar,
    country            varchar,
    orders_cnt         bigint,
    total_amount       decimal(18, 2),
    avg_check          decimal(18, 2),
    amount_rank        bigint,
    country_customers  bigint
) WITH (engine = 'MergeTree', order_by = ARRAY['customer_id']);

INSERT INTO clickhouse.reports.mart_customer_sales
SELECT c.customer_id, c.first_name, c.last_name, c.email, c.country,
       count(*),
       sum(f.sale_total_price),
       CAST(avg(f.sale_total_price) AS decimal(18, 2)),
       rank() OVER (ORDER BY sum(f.sale_total_price) DESC),
       count(*) OVER (PARTITION BY c.country)
FROM clickhouse.dwh.fact_sales f
JOIN clickhouse.dwh.dim_customer c ON c.customer_id = f.customer_id
GROUP BY c.customer_id, c.first_name, c.last_name, c.email, c.country;

-- 3. витрина продаж по времени (по месяцам)
DROP TABLE IF EXISTS clickhouse.reports.mart_time_sales;
CREATE TABLE clickhouse.reports.mart_time_sales (
    year                integer NOT NULL,
    month               integer NOT NULL,
    month_name          varchar,
    quarter             integer,
    orders_cnt          bigint,
    total_quantity      bigint,
    revenue             decimal(18, 2),
    avg_order           decimal(18, 2),
    prev_month_revenue  decimal(18, 2),
    revenue_change_pct  double,
    year_revenue        decimal(18, 2),
    year_share_pct      double
) WITH (engine = 'MergeTree', order_by = ARRAY['year', 'month']);

INSERT INTO clickhouse.reports.mart_time_sales
SELECT year, month, month_name, quarter, orders_cnt, total_quantity, revenue, avg_order,
       prev_revenue,
       round((revenue - prev_revenue) * 100.0 / prev_revenue, 2),
       year_revenue,
       round(revenue * 100.0 / year_revenue, 2)
FROM (
    SELECT d.year, d.month, d.month_name, d.quarter,
           count(*) AS orders_cnt,
           sum(f.sale_quantity) AS total_quantity,
           sum(f.sale_total_price) AS revenue,
           CAST(avg(f.sale_total_price) AS decimal(18, 2)) AS avg_order,
           lag(sum(f.sale_total_price)) OVER (ORDER BY d.year, d.month) AS prev_revenue,
           sum(sum(f.sale_total_price)) OVER (PARTITION BY d.year) AS year_revenue
    FROM clickhouse.dwh.fact_sales f
    JOIN clickhouse.dwh.dim_date d ON d.date_id = f.date_id
    GROUP BY d.year, d.month, d.month_name, d.quarter
) t;

-- 4. витрина продаж по магазинам
-- строка это магазин в конкретном городе, итоги по магазину в целом лежат в store_*
DROP TABLE IF EXISTS clickhouse.reports.mart_store_sales;
CREATE TABLE clickhouse.reports.mart_store_sales (
    store_name       varchar NOT NULL,
    city             varchar NOT NULL,
    country          varchar NOT NULL,
    orders_cnt       bigint,
    revenue          decimal(18, 2),
    store_orders     bigint,
    store_revenue    decimal(18, 2),
    store_avg_check  decimal(18, 2),
    store_rank       bigint
) WITH (engine = 'MergeTree', order_by = ARRAY['store_name', 'country', 'city']);

INSERT INTO clickhouse.reports.mart_store_sales
SELECT store_name, city, country, orders_cnt, revenue,
       store_orders, store_revenue,
       CAST(store_revenue / store_orders AS decimal(18, 2)),
       dense_rank() OVER (ORDER BY store_revenue DESC, store_name)
FROM (
    SELECT s.store_name,
           coalesce(s.city, '') AS city,
           coalesce(s.country, '') AS country,
           count(*) AS orders_cnt,
           sum(f.sale_total_price) AS revenue,
           sum(count(*)) OVER (PARTITION BY s.store_name) AS store_orders,
           sum(sum(f.sale_total_price)) OVER (PARTITION BY s.store_name) AS store_revenue
    FROM clickhouse.dwh.fact_sales f
    JOIN clickhouse.dwh.dim_store s ON s.store_id = f.store_id
    GROUP BY s.store_name, coalesce(s.city, ''), coalesce(s.country, '')
) t;

-- 5. витрина продаж по поставщикам
-- строка это поставщик в конкретной стране, итоги по поставщику в supplier_*
DROP TABLE IF EXISTS clickhouse.reports.mart_supplier_sales;
CREATE TABLE clickhouse.reports.mart_supplier_sales (
    supplier_name        varchar NOT NULL,
    country              varchar NOT NULL,
    orders_cnt           bigint,
    total_quantity       bigint,
    revenue              decimal(18, 2),
    avg_unit_price       decimal(18, 2),
    supplier_revenue     decimal(18, 2),
    supplier_avg_price   decimal(18, 2),
    supplier_rank        bigint
) WITH (engine = 'MergeTree', order_by = ARRAY['supplier_name', 'country']);

INSERT INTO clickhouse.reports.mart_supplier_sales
SELECT supplier_name, country, orders_cnt, total_quantity, revenue,
       CAST(price_sum / orders_cnt AS decimal(18, 2)),
       supplier_revenue,
       CAST(supplier_price_sum / supplier_orders AS decimal(18, 2)),
       dense_rank() OVER (ORDER BY supplier_revenue DESC, supplier_name)
FROM (
    SELECT su.supplier_name,
           coalesce(su.country, '') AS country,
           count(*) AS orders_cnt,
           sum(f.sale_quantity) AS total_quantity,
           sum(f.sale_total_price) AS revenue,
           sum(f.unit_price) AS price_sum,
           sum(count(*)) OVER (PARTITION BY su.supplier_name) AS supplier_orders,
           sum(sum(f.sale_total_price)) OVER (PARTITION BY su.supplier_name) AS supplier_revenue,
           sum(sum(f.unit_price)) OVER (PARTITION BY su.supplier_name) AS supplier_price_sum
    FROM clickhouse.dwh.fact_sales f
    JOIN clickhouse.dwh.dim_supplier su ON su.supplier_id = f.supplier_id
    GROUP BY su.supplier_name, coalesce(su.country, '')
) t;

-- 6. витрина качества продукции
DROP TABLE IF EXISTS clickhouse.reports.mart_product_quality;
CREATE TABLE clickhouse.reports.mart_product_quality (
    product_id            bigint NOT NULL,
    product_name          varchar,
    category              varchar,
    brand                 varchar,
    avg_rating            decimal(4, 2),
    reviews               integer,
    total_quantity        bigint,
    revenue               decimal(18, 2),
    rating_rank_best      bigint,
    rating_rank_worst     bigint,
    reviews_rank          bigint,
    rating_quantity_corr  double
) WITH (engine = 'MergeTree', order_by = ARRAY['product_id']);

INSERT INTO clickhouse.reports.mart_product_quality
SELECT product_id, product_name, category, brand, rating, reviews, total_quantity, revenue,
       rank() OVER (ORDER BY rating DESC),
       rank() OVER (ORDER BY rating ASC),
       rank() OVER (ORDER BY reviews DESC),
       -- корреляция одна на всю таблицу, считаем окном по всем товарам
       round(corr(CAST(rating AS double), CAST(total_quantity AS double)) OVER (), 4)
FROM (
    SELECT p.product_id, p.product_name, p.category, p.brand, p.rating, p.reviews,
           sum(f.sale_quantity) AS total_quantity,
           sum(f.sale_total_price) AS revenue
    FROM clickhouse.dwh.fact_sales f
    JOIN clickhouse.dwh.dim_product p ON p.product_id = f.product_id
    GROUP BY p.product_id, p.product_name, p.category, p.brand, p.rating, p.reviews
) t;

-- шаг 1: из postgres и clickhouse в модель звезда в clickhouse (база dwh)

-- собираем обе исходные таблицы в одну промежуточную в памяти trino
CREATE SCHEMA IF NOT EXISTS memory.stage;
DROP TABLE IF EXISTS memory.stage.sales;

CREATE TABLE memory.stage.sales AS
WITH all_rows AS (
    SELECT 'postgres' AS source, id,
           customer_first_name, customer_last_name, customer_age, customer_email, customer_country,
           customer_postal_code, customer_pet_type, customer_pet_name, customer_pet_breed,
           seller_first_name, seller_last_name, seller_email, seller_country, seller_postal_code,
           product_name, product_category, product_brand, product_price, product_quantity,
           pet_category, product_weight, product_color, product_size, product_material,
           product_description, product_rating, product_reviews, product_release_date, product_expiry_date,
           sale_date, sale_quantity, sale_total_price,
           store_name, store_location, store_city, store_state, store_country, store_phone, store_email,
           supplier_name, supplier_contact, supplier_email, supplier_phone, supplier_address,
           supplier_city, supplier_country
    FROM postgresql.public.mock_data
    UNION ALL
    SELECT 'clickhouse' AS source, id,
           customer_first_name, customer_last_name, customer_age, customer_email, customer_country,
           customer_postal_code, customer_pet_type, customer_pet_name, customer_pet_breed,
           seller_first_name, seller_last_name, seller_email, seller_country, seller_postal_code,
           product_name, product_category, product_brand, product_price, product_quantity,
           pet_category, product_weight, product_color, product_size, product_material,
           product_description, product_rating, product_reviews, product_release_date, product_expiry_date,
           sale_date, sale_quantity, sale_total_price,
           store_name, store_location, store_city, store_state, store_country, store_phone, store_email,
           supplier_name, supplier_contact, supplier_email, supplier_phone, supplier_address,
           supplier_city, supplier_country
    FROM clickhouse.raw.mock_data
)
SELECT
    -- id повторяются в каждом файле, поэтому делаем свой номер продажи
    row_number() OVER (ORDER BY source, id, customer_email) AS sale_id,
    *,
    CAST(date_parse(sale_date, '%c/%e/%Y') AS date) AS sale_dt
FROM all_rows;

CREATE SCHEMA IF NOT EXISTS clickhouse.dwh;

-- измерение покупателей (email уникален)
DROP TABLE IF EXISTS clickhouse.dwh.dim_customer;
CREATE TABLE clickhouse.dwh.dim_customer (
    customer_id  bigint NOT NULL,
    email        varchar NOT NULL,
    first_name   varchar,
    last_name    varchar,
    age          integer,
    country      varchar,
    postal_code  varchar,
    pet_type     varchar,
    pet_name     varchar,
    pet_breed    varchar
) WITH (engine = 'MergeTree', order_by = ARRAY['customer_id']);

INSERT INTO clickhouse.dwh.dim_customer
SELECT row_number() OVER (ORDER BY customer_email), customer_email,
       max(customer_first_name), max(customer_last_name), max(customer_age), max(customer_country),
       max(customer_postal_code), max(customer_pet_type), max(customer_pet_name), max(customer_pet_breed)
FROM memory.stage.sales
GROUP BY customer_email;

-- измерение продавцов (email уникален)
DROP TABLE IF EXISTS clickhouse.dwh.dim_seller;
CREATE TABLE clickhouse.dwh.dim_seller (
    seller_id    bigint NOT NULL,
    email        varchar NOT NULL,
    first_name   varchar,
    last_name    varchar,
    country      varchar,
    postal_code  varchar
) WITH (engine = 'MergeTree', order_by = ARRAY['seller_id']);

INSERT INTO clickhouse.dwh.dim_seller
SELECT row_number() OVER (ORDER BY seller_email), seller_email,
       max(seller_first_name), max(seller_last_name), max(seller_country), max(seller_postal_code)
FROM memory.stage.sales
GROUP BY seller_email;

-- измерение товаров: товар это название, категория и бренд
-- рейтинг в разных строках разный, поэтому берём средний, а отзывы суммируем
DROP TABLE IF EXISTS clickhouse.dwh.dim_product;
CREATE TABLE clickhouse.dwh.dim_product (
    product_id    bigint NOT NULL,
    product_name  varchar NOT NULL,
    category      varchar NOT NULL,
    brand         varchar NOT NULL,
    pet_category  varchar,
    color         varchar,
    size          varchar,
    material      varchar,
    weight        decimal(10, 2),
    avg_price     decimal(10, 2),
    rating        decimal(4, 2),
    reviews       integer,
    description   varchar,
    release_date  date,
    expiry_date   date
) WITH (engine = 'MergeTree', order_by = ARRAY['product_id']);

INSERT INTO clickhouse.dwh.dim_product
SELECT row_number() OVER (ORDER BY product_name, product_category, product_brand),
       product_name, product_category, product_brand,
       max(pet_category), max(product_color), max(product_size), max(product_material),
       max(product_weight),
       CAST(avg(product_price) AS decimal(10, 2)),
       CAST(avg(product_rating) AS decimal(4, 2)),
       CAST(sum(product_reviews) AS integer),
       max(product_description),
       max(CAST(date_parse(product_release_date, '%c/%e/%Y') AS date)),
       max(CAST(date_parse(product_expiry_date, '%c/%e/%Y') AS date))
FROM memory.stage.sales
GROUP BY product_name, product_category, product_brand;

-- измерение магазинов: у одного названия в каждой строке свой город и страна,
-- поэтому ключ email, а название храним как атрибут
DROP TABLE IF EXISTS clickhouse.dwh.dim_store;
CREATE TABLE clickhouse.dwh.dim_store (
    store_id    bigint NOT NULL,
    email       varchar NOT NULL,
    store_name  varchar,
    location    varchar,
    city        varchar,
    state       varchar,
    country     varchar,
    phone       varchar
) WITH (engine = 'MergeTree', order_by = ARRAY['store_id']);

INSERT INTO clickhouse.dwh.dim_store
SELECT row_number() OVER (ORDER BY store_email), store_email,
       max(store_name), max(store_location), max(store_city), max(store_state),
       max(store_country), max(store_phone)
FROM memory.stage.sales
GROUP BY store_email;

-- измерение поставщиков, так же как магазины
DROP TABLE IF EXISTS clickhouse.dwh.dim_supplier;
CREATE TABLE clickhouse.dwh.dim_supplier (
    supplier_id    bigint NOT NULL,
    email          varchar NOT NULL,
    supplier_name  varchar,
    contact        varchar,
    phone          varchar,
    address        varchar,
    city           varchar,
    country        varchar
) WITH (engine = 'MergeTree', order_by = ARRAY['supplier_id']);

INSERT INTO clickhouse.dwh.dim_supplier
SELECT row_number() OVER (ORDER BY supplier_email), supplier_email,
       max(supplier_name), max(supplier_contact), max(supplier_phone), max(supplier_address),
       max(supplier_city), max(supplier_country)
FROM memory.stage.sales
GROUP BY supplier_email;

-- измерение дат, ключ вида 20210514
DROP TABLE IF EXISTS clickhouse.dwh.dim_date;
CREATE TABLE clickhouse.dwh.dim_date (
    date_id      integer NOT NULL,
    full_date    date NOT NULL,
    year         integer,
    quarter      integer,
    month        integer,
    month_name   varchar,
    day          integer,
    day_of_week  integer
) WITH (engine = 'MergeTree', order_by = ARRAY['date_id']);

INSERT INTO clickhouse.dwh.dim_date
SELECT DISTINCT
       CAST(format_datetime(sale_dt, 'yyyyMMdd') AS integer),
       sale_dt,
       year(sale_dt), quarter(sale_dt), month(sale_dt),
       format_datetime(sale_dt, 'MMMM'),
       day(sale_dt), day_of_week(sale_dt)
FROM memory.stage.sales;

-- таблица фактов
DROP TABLE IF EXISTS clickhouse.dwh.fact_sales;
CREATE TABLE clickhouse.dwh.fact_sales (
    sale_id           bigint NOT NULL,
    date_id           integer NOT NULL,
    customer_id       bigint NOT NULL,
    seller_id         bigint NOT NULL,
    product_id        bigint NOT NULL,
    store_id          bigint NOT NULL,
    supplier_id       bigint NOT NULL,
    sale_quantity     integer,
    unit_price        decimal(10, 2),
    sale_total_price  decimal(10, 2),
    source            varchar
) WITH (engine = 'MergeTree', order_by = ARRAY['sale_id']);

-- ключи измерений ищем по натуральным ключам
INSERT INTO clickhouse.dwh.fact_sales
SELECT s.sale_id,
       d.date_id, c.customer_id, se.seller_id, p.product_id, st.store_id, su.supplier_id,
       s.sale_quantity, s.product_price, s.sale_total_price, s.source
FROM memory.stage.sales s
JOIN clickhouse.dwh.dim_date d      ON d.full_date = s.sale_dt
JOIN clickhouse.dwh.dim_customer c  ON c.email = s.customer_email
JOIN clickhouse.dwh.dim_seller se   ON se.email = s.seller_email
JOIN clickhouse.dwh.dim_product p   ON p.product_name = s.product_name
                                   AND p.category = s.product_category
                                   AND p.brand = s.product_brand
JOIN clickhouse.dwh.dim_store st    ON st.email = s.store_email
JOIN clickhouse.dwh.dim_supplier su ON su.email = s.supplier_email;

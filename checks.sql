-- проверочные запросы, выполнять в clickhouse (DBeaver, порт 8124)

-- ==== исходные данные и звезда ====

-- в источниках по 5000 строк (в postgres проверяется так же: select count(*) from mock_data)
SELECT count() FROM raw.mock_data;

-- в факте 10000 строк и сумма как в исходных файлах (2529852.12)
SELECT count() AS rows, sum(sale_total_price) AS total, countIf(source = 'postgres') AS from_pg,
       countIf(source = 'clickhouse') AS from_ch
FROM dwh.fact_sales;

-- размеры измерений
SELECT 'customer' AS dim, count() FROM dwh.dim_customer
UNION ALL SELECT 'seller', count() FROM dwh.dim_seller
UNION ALL SELECT 'product', count() FROM dwh.dim_product
UNION ALL SELECT 'store', count() FROM dwh.dim_store
UNION ALL SELECT 'supplier', count() FROM dwh.dim_supplier
UNION ALL SELECT 'date', count() FROM dwh.dim_date;

-- у каждого факта есть все измерения (ожидаем 10000)
SELECT count()
FROM dwh.fact_sales f
JOIN dwh.dim_customer c ON c.customer_id = f.customer_id
JOIN dwh.dim_seller se ON se.seller_id = f.seller_id
JOIN dwh.dim_product p ON p.product_id = f.product_id
JOIN dwh.dim_store st ON st.store_id = f.store_id
JOIN dwh.dim_supplier su ON su.supplier_id = f.supplier_id
JOIN dwh.dim_date d ON d.date_id = f.date_id;

-- ==== 1. витрина продаж по продуктам ====

-- топ-10 самых продаваемых продуктов
SELECT product_name, category, brand, total_quantity, revenue
FROM reports.mart_product_sales
ORDER BY quantity_rank
LIMIT 10;

-- общая выручка по категориям
SELECT category, any(category_revenue) AS category_revenue
FROM reports.mart_product_sales
GROUP BY category
ORDER BY category_revenue DESC;

-- средний рейтинг и количество отзывов для каждого продукта
SELECT product_name, category, brand, avg_rating, reviews
FROM reports.mart_product_sales
ORDER BY product_name, category, brand;

-- ==== 2. витрина продаж по клиентам ====

-- топ-10 клиентов по сумме покупок
SELECT first_name, last_name, email, country, total_amount
FROM reports.mart_customer_sales
ORDER BY amount_rank
LIMIT 10;

-- распределение клиентов по странам
SELECT country, any(country_customers) AS customers
FROM reports.mart_customer_sales
GROUP BY country
ORDER BY customers DESC;

-- средний чек для каждого клиента
SELECT first_name, last_name, email, orders_cnt, avg_check
FROM reports.mart_customer_sales
ORDER BY avg_check DESC;

-- ==== 3. витрина продаж по времени ====

-- месячные тренды и сравнение с прошлым месяцем
SELECT year, month, month_name, orders_cnt, revenue, prev_month_revenue, revenue_change_pct, year_share_pct
FROM reports.mart_time_sales
ORDER BY year, month;

-- годовые итоги
SELECT year, sum(orders_cnt) AS orders, sum(revenue) AS revenue
FROM reports.mart_time_sales
GROUP BY year;

-- сравнение выручки по кварталам
SELECT year, quarter, sum(revenue) AS revenue
FROM reports.mart_time_sales
GROUP BY year, quarter
ORDER BY year, quarter;

-- средний размер заказа по месяцам
SELECT year, month, month_name, avg_order
FROM reports.mart_time_sales
ORDER BY year, month;

-- ==== 4. витрина продаж по магазинам ====

-- топ-5 магазинов по выручке
SELECT DISTINCT store_rank, store_name, store_revenue, store_orders, store_avg_check
FROM reports.mart_store_sales
WHERE store_rank <= 5
ORDER BY store_rank;

-- распределение продаж по странам
SELECT country, sum(orders_cnt) AS orders, sum(revenue) AS revenue
FROM reports.mart_store_sales
GROUP BY country
ORDER BY revenue DESC;

-- распределение продаж по городам
SELECT country, city, sum(orders_cnt) AS orders, sum(revenue) AS revenue
FROM reports.mart_store_sales
GROUP BY country, city
ORDER BY revenue DESC;

-- средний чек для каждого магазина
SELECT DISTINCT store_name, store_orders, store_avg_check
FROM reports.mart_store_sales
ORDER BY store_avg_check DESC;

-- ==== 5. витрина продаж по поставщикам ====

-- топ-5 поставщиков по выручке
SELECT DISTINCT supplier_rank, supplier_name, supplier_revenue
FROM reports.mart_supplier_sales
WHERE supplier_rank <= 5
ORDER BY supplier_rank;

-- средняя цена товаров каждого поставщика
SELECT DISTINCT supplier_name, supplier_avg_price
FROM reports.mart_supplier_sales
ORDER BY supplier_avg_price DESC;

-- распределение продаж по странам поставщиков
SELECT country, sum(orders_cnt) AS orders, sum(revenue) AS revenue
FROM reports.mart_supplier_sales
GROUP BY country
ORDER BY revenue DESC;

-- ==== 6. витрина качества продукции ====

-- продукты с самым высоким рейтингом
SELECT product_name, category, brand, avg_rating, reviews, total_quantity
FROM reports.mart_product_quality
WHERE rating_rank_best <= 10
ORDER BY avg_rating DESC, product_name;

-- продукты с самым низким рейтингом
SELECT product_name, category, brand, avg_rating, reviews, total_quantity
FROM reports.mart_product_quality
WHERE rating_rank_worst <= 10
ORDER BY avg_rating, product_name;

-- корреляция между рейтингом и объёмом продаж
-- (значение из витрины и пересчёт средствами clickhouse должны совпасть)
SELECT any(rating_quantity_corr) AS corr_from_mart,
       round(corr(toFloat64(avg_rating), toFloat64(total_quantity)), 4) AS corr_check
FROM reports.mart_product_quality;

-- продукты с наибольшим количеством отзывов
SELECT product_name, category, brand, reviews, avg_rating
FROM reports.mart_product_quality
ORDER BY reviews_rank
LIMIT 10;

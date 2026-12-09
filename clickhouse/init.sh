#!/bin/bash
# исходная таблица в clickhouse: файлы MOCK_DATA.csv, MOCK_DATA (1).csv ... MOCK_DATA (4).csv
set -e

ch() {
    clickhouse client --user "$CLICKHOUSE_USER" --password "$CLICKHOUSE_PASSWORD" "$@"
}

ch -n <<'SQL'
CREATE DATABASE IF NOT EXISTS raw;

CREATE TABLE IF NOT EXISTS raw.mock_data (
    id                   Int32,
    customer_first_name  Nullable(String),
    customer_last_name   Nullable(String),
    customer_age         Nullable(Int32),
    customer_email       Nullable(String),
    customer_country     Nullable(String),
    customer_postal_code Nullable(String),
    customer_pet_type    Nullable(String),
    customer_pet_name    Nullable(String),
    customer_pet_breed   Nullable(String),
    seller_first_name    Nullable(String),
    seller_last_name     Nullable(String),
    seller_email         Nullable(String),
    seller_country       Nullable(String),
    seller_postal_code   Nullable(String),
    product_name         Nullable(String),
    product_category     Nullable(String),
    product_price        Nullable(Decimal(10, 2)),
    product_quantity     Nullable(Int32),
    sale_date            Nullable(String),
    sale_customer_id     Nullable(Int32),
    sale_seller_id       Nullable(Int32),
    sale_product_id      Nullable(Int32),
    sale_quantity        Nullable(Int32),
    sale_total_price     Nullable(Decimal(10, 2)),
    store_name           Nullable(String),
    store_location       Nullable(String),
    store_city           Nullable(String),
    store_state          Nullable(String),
    store_country        Nullable(String),
    store_phone          Nullable(String),
    store_email          Nullable(String),
    pet_category         Nullable(String),
    product_weight       Nullable(Decimal(10, 2)),
    product_color        Nullable(String),
    product_size         Nullable(String),
    product_brand        Nullable(String),
    product_material     Nullable(String),
    product_description  Nullable(String),
    product_rating       Nullable(Decimal(3, 1)),
    product_reviews      Nullable(Int32),
    product_release_date Nullable(String),
    product_expiry_date  Nullable(String),
    supplier_name        Nullable(String),
    supplier_contact     Nullable(String),
    supplier_email       Nullable(String),
    supplier_phone       Nullable(String),
    supplier_address     Nullable(String),
    supplier_city        Nullable(String),
    supplier_country     Nullable(String)
) ENGINE = MergeTree ORDER BY id;
SQL

# грузим первые 5 файлов, пустые поля становятся NULL
for f in "MOCK_DATA.csv" "MOCK_DATA (1).csv" "MOCK_DATA (2).csv" "MOCK_DATA (3).csv" "MOCK_DATA (4).csv"; do
    echo "load $f"
    ch -q "INSERT INTO raw.mock_data FORMAT CSVWithNames" < "/data/$f"
done

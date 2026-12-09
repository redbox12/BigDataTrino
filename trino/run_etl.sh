#!/bin/bash
# запускает sql скрипты trino по порядку
set -e

SERVER=http://trino:8080

# ждём пока trino начнёт принимать запросы
until trino --server $SERVER --execute "select 1" > /dev/null 2>&1; do
    echo "жду trino..."
    sleep 3
done

for f in /etl/sql/*.sql; do
    echo "=== $f"
    trino --server $SERVER --file "$f"
done

echo "etl готов"

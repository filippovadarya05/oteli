USE hotel_bookings;

-- Загрузка данных из CSV (LOAD DATA)
DROP TABLE IF EXISTS raw_bookings_import;

CREATE TABLE raw_bookings_import (
    hotel_name VARCHAR(100),
    client_name VARCHAR(150),
    check_in VARCHAR(50),
    price_text VARCHAR(50),
    status_text VARCHAR(50)
);

LOAD DATA INFILE 'C:/Users/student/Desktop/bookings_import.csv'
INTO TABLE raw_bookings_import
CHARACTER SET utf8mb4
FIELDS TERMINATED BY ';'
LINES TERMINATED BY '\r\n'
IGNORE 1 ROWS
(hotel_name, client_name, check_in, price_text, status_text);

UPDATE raw_bookings_import SET client_name = NULL WHERE TRIM(client_name) = '';
UPDATE raw_bookings_import SET price_text = NULL WHERE TRIM(price_text) = '';

-- Проверка на пропуски (ISNULL, COALESCE) и поиск дубликатов
SELECT
    hotel_name,
    ISNULL(client_name) AS empty_client,
    COALESCE(client_name, 'Не указан') AS client_fixed,
    COALESCE(price_text, '0,00') AS price_fixed
FROM raw_bookings_import
WHERE client_name IS NULL OR price_text IS NULL;

SELECT hotel_name, client_name, check_in, price_text, COUNT(*) AS cnt
FROM raw_bookings_import
GROUP BY hotel_name, client_name, check_in, price_text
HAVING COUNT(*) > 1;

-- Унификация справочных данных
UPDATE raw_bookings_import
SET hotel_name = CASE
    WHEN LOWER(TRIM(hotel_name)) = 'гранд' THEN 'Гранд'
    WHEN LOWER(TRIM(hotel_name)) = 'приморский' THEN 'Приморский'
    WHEN LOWER(TRIM(hotel_name)) = 'горный воздух' THEN 'Горный воздух'
    ELSE hotel_name
END;

UPDATE raw_bookings_import
SET status_text = CASE
    WHEN LOWER(TRIM(status_text)) IN ('подтверждено', 'confirmed') THEN 'Подтверждено'
    WHEN LOWER(TRIM(status_text)) IN ('отменено', 'canceled') THEN 'Отменено'
    ELSE status_text
END;

-- Преобразование типов данных (CONVERT, REPLACE, STR_TO_DATE)
DROP TABLE IF EXISTS clean_bookings_analytics;

CREATE TABLE clean_bookings_analytics (
    id INT AUTO_INCREMENT PRIMARY KEY,
    hotel_name VARCHAR(100),
    client_name VARCHAR(150),
    check_in_date DATE,
    price DECIMAL(10,2),
    booking_status VARCHAR(50)
);

INSERT INTO clean_bookings_analytics (hotel_name, client_name, check_in_date, price, booking_status)
SELECT DISTINCT
    hotel_name,
    COALESCE(client_name, 'Не указан'),
    STR_TO_DATE(check_in, '%d.%m.%Y'),
    CONVERT(REPLACE(REPLACE(COALESCE(price_text, '0,00'), ' ', ''), ',', '.'), DECIMAL(10,2)),
    status_text
FROM raw_bookings_import;

-- Проверка данных на наличие выбросов
SELECT *
FROM clean_bookings_analytics
WHERE price = 0
   OR price > (SELECT AVG(price) + 2 * STDDEV(price) FROM clean_bookings_analytics);

DELETE FROM clean_bookings_analytics
WHERE price = 0 OR price > 100000;

-- Вычисление описательных статистик (среднее, ст. отклонение, мода, медиана, квартили)
SELECT
    ROUND(AVG(price), 2) AS avg_price,
    ROUND(STDDEV(price), 2) AS std_price,
    MIN(price) AS min_price,
    MAX(price) AS max_price
FROM clean_bookings_analytics;

SELECT hotel_name AS mode_hotel, COUNT(*) AS cnt
FROM clean_bookings_analytics
GROUP BY hotel_name
ORDER BY cnt DESC
LIMIT 1;

WITH sorted AS (
    SELECT
        price,
        ROW_NUMBER() OVER (ORDER BY price) AS rn,
        COUNT(*) OVER () AS n
    FROM clean_bookings_analytics
)
SELECT
    MAX(CASE WHEN rn = FLOOR((n + 1) * 0.25) THEN price END) AS q1,
    AVG(CASE WHEN rn IN (FLOOR((n + 1) / 2), CEIL((n + 1) / 2)) THEN price END) AS median,
    MAX(CASE WHEN rn = FLOOR((n + 1) * 0.75) THEN price END) AS q3
FROM sorted;

-- Ранжирование данных (DENSE_RANK)
SELECT
    hotel_name,
    client_name,
    price,
    DENSE_RANK() OVER (PARTITION BY hotel_name ORDER BY price DESC) AS rank_in_hotel
FROM clean_bookings_analytics;

-- Разбивка данных на группы (NTILE)
SELECT
    client_name,
    hotel_name,
    price,
    NTILE(4) OVER (ORDER BY price) AS price_group
FROM clean_bookings_analytics;

-- Смещение (LAG)
SELECT
    check_in_date,
    hotel_name,
    price,
    COALESCE(LAG(price, 1) OVER (ORDER BY check_in_date), 0) AS prev_price,
    price - COALESCE(LAG(price, 1) OVER (ORDER BY check_in_date), 0) AS price_diff
FROM clean_bookings_analytics;


-- Фреймы (ROWS) и расчет скользящего среднего
SELECT
    check_in_date,
    hotel_name,
    price,
    ROUND(
        AVG(price) OVER (
            ORDER BY check_in_date
            ROWS BETWEEN 2 PRECEDING AND CURRENT ROW
        ), 2
    ) AS moving_avg
FROM clean_bookings_analytics;

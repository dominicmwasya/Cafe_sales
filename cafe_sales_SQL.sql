-- STEP 1 — DATABASE & STAGING TABLE
CREATE DATABASE cafe_sales;
USE cafe_sales;


-- Staging table: every column is TEXT so the raw CSV
-- loads without type-cast errors.
DROP TABLE IF EXISTS raw_cafe_sales;
CREATE TABLE raw_cafe_sales (
    transaction_id   TEXT,
    item             TEXT,
    quantity         TEXT,
    price_per_unit   TEXT,
    total_spent      TEXT,
    payment_method   TEXT,
    location         TEXT,
    transaction_date TEXT
);

SELECT * FROM raw_cafe_sales;

-- STEP 2 — CREATE A CLEAN TABLE  FOR ANALYSIS
DROP TABLE IF EXISTS cafe_sales_clean;
CREATE TABLE cafe_sales_clean (
    transaction_id   VARCHAR(20)    NOT NULL,
    item             VARCHAR(50)    NULL,
    quantity         INT            NULL,
    price_per_unit   DECIMAL(6,2)   NULL,
    total_spent      DECIMAL(8,2)   NULL,
    payment_method   VARCHAR(30)    NULL,
    location         VARCHAR(20)    NULL,
    transaction_date DATE           NULL,
    -- enrichment columns added during cleaning
    month_num        TINYINT        NULL COMMENT '1=Jan … 12=Dec',
    month_name       VARCHAR(10)    NULL,
    day_of_week      VARCHAR(10)    NULL,
    quarter          TINYINT        NULL COMMENT '1–4',
    is_weekend       TINYINT(1)     NULL COMMENT '1=Sat/Sun, 0=weekday'
);


/* STEP 3 — LOAD RAW DATA INTO CLEAN TABLE (IDs only first) 
We insert just the transaction_id in this step to anchor every row.
All other columns default to NULL and are filled in by the focused UPDATE steps below.
This makes each transformation independently visible and easy to re-run or debug. */

INSERT INTO  cafe_sales_clean (transaction_id)
SELECT TRIM(transaction_id)
FROM  raw_cafe_sales;

-- Quick check: row count must match source (10,000)
SELECT COUNT(*) AS rows_inserted FROM cafe_sales_clean;
 

/* STEP 3a — CLEAN TEXT COLUMNS (item, payment_method, location)
Replace sentinel strings and whitespace with NULL.
These three columns share the same rule so we handle them together in one UPDATE. */

UPDATE cafe_sales_clean c
JOIN raw_cafe_sales r ON c.transaction_id = r.transaction_id
SET
    c.item = CASE
        WHEN TRIM(r.item) IN ('UNKNOWN', 'ERROR', '', 'NULL') THEN NULL
        ELSE TRIM(r.item)
    END;
    
UPDATE cafe_sales_clean c
JOIN raw_cafe_sales r ON c.transaction_id = r.transaction_id
SET
	c.payment_method = CASE
		WHEN TRIM(r.payment_method) IN ('UNKNOWN', 'ERROR', '', 'NULL') THEN NULL
        ELSE TRIM(r.payment_method)
        END;

UPDATE cafe_sales_clean c
JOIN raw_cafe_sales r ON c.transaction_id = r.transaction_id
SET
	c.location = CASE
        WHEN TRIM(r.location) IN ('UNKNOWN', 'ERROR', '', 'NULL') THEN NULL
        ELSE TRIM(r.location)
    END;
    
-- Mini-check: no sentinel strings should remain
SELECT
    SUM(item           IN ('UNKNOWN','ERROR')) AS bad_item,
    SUM(payment_method IN ('UNKNOWN','ERROR')) AS bad_payment,
    SUM(location       IN ('UNKNOWN','ERROR')) AS bad_location
FROM cafe_sales_clean;
-- Expected: 0  0  0

/* STEP 3b — CLEAN NUMERIC COLUMNS (quantity, price_per_unit)
Use REGEXP to guard against non-numeric strings
before casting. Any value that fails the pattern
(e.g. 'UNKNOWN', 'ERROR', '') becomes NULL.

Here is the breakdown of that Regular Expression (REGEXP):
^: Start at the very beginning of the text.
[0-9]+: Look for one or more digits (0 through 9).
$: Ensure the text ends immediately after those digits (no trailing letters or symbols).
TRIM(): Removes any accidental spaces before checking. */

UPDATE cafe_sales_clean c
JOIN   raw_cafe_sales   r ON TRIM(r.transaction_id) = c.transaction_id
SET
    c.quantity = CASE
        WHEN TRIM(r.quantity) REGEXP '^[0-9]+$'
            THEN CAST(TRIM(r.quantity) AS UNSIGNED)
        ELSE NULL
    END,
 
    c.price_per_unit = CASE
        WHEN TRIM(r.price_per_unit) REGEXP '^[0-9]+(\\.[0-9]+)?$'
            THEN CAST(TRIM(r.price_per_unit) AS DECIMAL(6,2))
        ELSE NULL
    END;
 
 -- Mini-check: confirm numeric ranges look sensible
SELECT
    MIN(quantity)       AS min_qty,
    MAX(quantity)       AS max_qty,
    MIN(price_per_unit) AS min_price,
    MAX(price_per_unit) AS max_price,
    SUM(quantity       IS NULL) AS null_qty,
    SUM(price_per_unit IS NULL) AS null_price
FROM cafe_sales_clean;
-- Expected: qty 1-5, price 1.00-5.00, small null counts

/* STEP 3c — CLEAN total_spent
CALCULATE total_spent FROM quantity × price_per_unit
We skip cleaning the raw total_spent value entirely.
In this dataset total_spent is always exactly
quantity × price_per_unit — no discounts, no manual
overrides, no rounding differences — so recalculating
it directly is simpler and guaranteed correct.
Only rows where BOTH source columns are non-NULL
get a value; the rest stay NULL intentionally
(they have no quantity or price to calculate from). */

 UPDATE cafe_sales_clean
SET    total_spent = ROUND(quantity * price_per_unit, 2)
WHERE  quantity       IS NOT NULL
  AND  price_per_unit IS NOT NULL;
  
-- Mini-check: confirm fill rate and value range
SELECT
    SUM(total_spent IS NOT NULL) AS filled,
    SUM(total_spent IS NULL)     AS unfillable,
    MIN(total_spent)             AS min_total,
    MAX(total_spent)             AS max_total
FROM cafe_sales_clean;
-- unfillable rows had no quantity AND/OR no price in the source


/* STEP 3d — CLEAN transaction_date
The source column is plain TEXT in the format
'YYYY-MM-DD'. We validate the pattern with REGEXP
before parsing — any value that doesn't match
(including 'UNKNOWN', blank, or malformed dates)
is set to NULL rather than causing a cast error.

Here is the breakdown of the REGEXP pattern:
^: Starts at the very beginning of the string.
[0-9]{4}:Matches exactly 4 digits (the Year).
-: Matches a literal hyphen.
[0-9]{2}: Matches exactly 2 digits (the Month).
-: Matches another literal hyphen.
[0-9]{2}: Matches exactly 2 digits (the Day).
$: Ensures the string ends right there (no extra text after the date).
 */

UPDATE cafe_sales_clean c
JOIN   raw_cafe_sales   r ON TRIM(r.transaction_id) = c.transaction_id
SET
    c.transaction_date = CASE
        WHEN TRIM(r.transaction_date) REGEXP '^[0-9]{4}-[0-9]{2}-[0-9]{2}$'
            THEN STR_TO_DATE(TRIM(r.transaction_date), '%Y-%m-%d')
        ELSE NULL
    END;

-- Mini-check: date range and null count
SELECT
    MIN(transaction_date)         AS earliest_date,
    MAX(transaction_date)         AS latest_date,
    SUM(transaction_date IS NULL) AS null_dates
FROM cafe_sales_clean;


-- STEP 4 — ADD ENRICHMENT / DERIVED COLUMNS
-- These are used directly as Power BI dimensions.

UPDATE cafe_sales_clean
SET
    month_num   = MONTH(transaction_date),
    month_name  = MONTHNAME(transaction_date),
    day_of_week = DAYNAME(transaction_date),
    quarter     = QUARTER(transaction_date),
    is_weekend  = CASE
                      WHEN DAYOFWEEK(transaction_date) IN (1, 7) THEN 1
                      ELSE 0
				END
WHERE transaction_date IS NOT NULL;
 
 
 -- STEP 5 — FULL VALIDATION & QA
 
 -- 5a. Row count should equal 10,000
 SELECT COUNT(*) AS total_rows FROM cafe_sales_clean;
 
 -- 5b. Null counts per column (for documentation)
SELECT
    SUM(item            IS NULL) AS null_item,
    SUM(quantity        IS NULL) AS null_quantity,
    SUM(price_per_unit  IS NULL) AS null_price,
    SUM(total_spent     IS NULL) AS null_total,
    SUM(payment_method  IS NULL) AS null_payment,
    SUM(location        IS NULL) AS null_location,
    SUM(transaction_date IS NULL) AS null_date
FROM cafe_sales_clean;
 
-- 5c. Confirm valid item values only
SELECT DISTINCT item FROM cafe_sales_clean ORDER BY item;

-- 5d. Confirm valid payment values only
SELECT DISTINCT payment_method 
FROM cafe_sales_clean 
ORDER BY payment_method;

-- 5e. Confirm valid location values only
SELECT DISTINCT location 
FROM cafe_sales_clean 
ORDER BY location;

-- 5f. Fill rate check — how many rows have a usable total_spent
--     vs how many were lost due to missing quantity or price.
--     Since total_spent is calculated from quantity × price_per_unit
--     in Step 3c, a missing total_spent means the source row had
--     no quantity AND/OR no price to calculate from — not a bug,
--     just genuinely incomplete source data.
SELECT
    COUNT(*)                          AS total_rows,
    SUM(total_spent IS NOT NULL)      AS rows_with_total,
    SUM(total_spent IS NULL)          AS rows_without_total,
    ROUND(SUM(total_spent IS NOT NULL) * 100.0 / COUNT(*), 1) AS pct_filled
FROM cafe_sales_clean;

-- 5g. Business logic check — flag any total_spent outside the
--     expected range for a single cafe transaction ($1–$100).
--     A result > 0 means a bad quantity or price slipped through
--     the REGEXP guard in Step 3b and produced an implausible total.
SELECT COUNT(*) AS suspicious_rows
FROM cafe_sales_clean
WHERE total_spent IS NOT NULL
  AND (total_spent < 1.00 OR total_spent > 100.00);
-- Expected: 0

-- 5h. Date range check
SELECT
    MIN(transaction_date) AS earliest,
    MAX(transaction_date) AS latest
FROM cafe_sales_clean;

-- 5i. Revenue summary for Power BI sense-check
SELECT
    COUNT(*)                          AS total_transactions,
    ROUND(SUM(total_spent), 2)        AS total_revenue,
    ROUND(AVG(total_spent), 2)        AS avg_order_value,
    ROUND(AVG(quantity),    2)        AS avg_quantity,
    MIN(transaction_date)             AS date_from,
    MAX(transaction_date)             AS date_to
FROM cafe_sales_clean
WHERE total_spent IS NOT NULL;



-- STEP 6 — ANALYTICAL QUERIES

-- Revenue by item
SELECT
	item,
    COUNT(*)    AS order_count,
    SUM(total_spent) AS revenue,
    AVG(total_spent) AS avg_order_value
FROM cafe_sales_clean
WHERE item IS NOT NULL AND total_spent IS NOT NULL
GROUP BY item
ORDER BY revenue DESC;

-- Revenue by month
SELECT
    month_num,
    month_name,
    COUNT(*)                       AS transactions,
    ROUND(SUM(total_spent), 2)     AS monthly_revenue
FROM cafe_sales_clean
WHERE transaction_date IS NOT NULL AND total_spent IS NOT NULL
GROUP BY month_num, month_name
ORDER BY month_num;


-- Revenue by day of week
SELECT
    day_of_week,
    COUNT(*)                       AS transactions,
    ROUND(SUM(total_spent), 2)     AS revenue
FROM cafe_sales_clean
WHERE transaction_date IS NOT NULL AND total_spent IS NOT NULL
GROUP BY day_of_week
ORDER BY FIELD(day_of_week,
    'Monday','Tuesday','Wednesday','Thursday','Friday','Saturday','Sunday');
    
-- Revenue by location
SELECT
    location,
    COUNT(*)                       AS transactions,
    ROUND(SUM(total_spent), 2)     AS revenue,
    ROUND(AVG(total_spent), 2)     AS avg_order_value
FROM cafe_sales_clean
WHERE location IS NOT NULL AND total_spent IS NOT NULL
GROUP BY location
ORDER BY revenue DESC;

-- Payment method breakdown
SELECT
    payment_method,
    COUNT(*)                          AS transactions,
    ROUND(COUNT(*) * 100.0
          / SUM(COUNT(*)) OVER(), 1)  AS pct_share,
    ROUND(SUM(total_spent), 2)        AS revenue
FROM cafe_sales_clean
WHERE payment_method IS NOT NULL AND total_spent IS NOT NULL
GROUP BY payment_method
ORDER BY revenue DESC;


-- Weekend vs weekday performance
SELECT
    CASE WHEN is_weekend = 1 THEN 'Weekend' ELSE 'Weekday' END AS day_type,
    COUNT(*)                       AS transactions,
    ROUND(SUM(total_spent), 2)     AS revenue,
    ROUND(AVG(total_spent), 2)     AS avg_order_value
FROM cafe_sales_clean
WHERE is_weekend IS NOT NULL AND total_spent IS NOT NULL
GROUP BY is_weekend
ORDER BY is_weekend DESC;



-- STEP 7 — CLEAN EXPORT VIEW
CREATE VIEW v_cafe_sales_clean AS
SELECT
    transaction_id,
    item,
    quantity,
    price_per_unit,
    total_spent,
    payment_method,
    location,
    transaction_date,
    month_num,
    month_name,
    day_of_week,
    quarter,
    is_weekend
FROM cafe_sales_clean;


ALTER VIEW v_cafe_sales_clean AS
SELECT
    *,
    CASE day_of_week
        WHEN 'Monday'    THEN 1
        WHEN 'Tuesday'   THEN 2
        WHEN 'Wednesday' THEN 3
        WHEN 'Thursday'  THEN 4
        WHEN 'Friday'    THEN 5
        WHEN 'Saturday'  THEN 6
        WHEN 'Sunday'    THEN 7
    END AS day_sort
FROM cafe_sales_clean;
# Cafe Sales Analytics Dashboard

An end-to-end data analytics project covering data cleaning in MySQL and interactive dashboard development in Power BI, built using a real-world dirty cafe sales dataset of 10,000 transactions.

---

## Tools & Technologies

- **MySQL** — data cleaning, transformation, and validation
- **Power BI Desktop** — data modelling, DAX measures, and dashboard development
- **DAX** — custom measures for KPIs, time intelligence, and performance analysis

---

## Dataset

- **Source:** `dirty_cafe_sales.csv`
- **Size:** 10,000 rows, 8 columns
- **Columns:** Transaction ID, Item, Quantity, Price Per Unit, Total Spent, Payment Method, Location, Transaction Date
- **Issues identified:**
  - 3,265 null / invalid Location values
  - 2,579 null / invalid Payment Method values
  - 333 null / invalid Item values
  - 173 invalid Total Spent values (stored as VARCHAR containing 'ERROR' / 'UNKNOWN')
  - 159 null Transaction Dates
  - Sentinel strings ('ERROR', 'UNKNOWN') used in place of NULL across multiple columns
  - Total Spent stored as TEXT instead of a numeric type

---

## Part 1 — Data Cleaning (MySQL)

The cleaning pipeline follows a deliberate staging → clean table approach to preserve the raw source data while producing a fully typed, validated output table.

### Pipeline steps

| Step | Description |
|---|---|
| 1 | Create database and staging table with all TEXT columns to absorb raw CSV without type errors |
| 2 | Load raw CSV into staging table via `LOAD DATA INFILE` |
| 3 | Insert transaction IDs into clean table as anchor rows |
| 3a | Clean text columns — replace sentinel strings and whitespace with NULL (Item, Payment Method, Location) |
| 3b | Clean numeric columns — REGEXP guard before CAST (Quantity, Price Per Unit) |
| 3c | Calculate Total Spent directly from `Quantity × Price Per Unit` — skipped raw value entirely as dataset has no discounts or manual overrides |
| 3d | Parse Transaction Date from TEXT to DATE type using STR_TO_DATE with REGEXP validation |
| 4 | Add enrichment columns — Month Number, Month Name, Day of Week, Quarter, Is Weekend |
| 5 | Full validation — row counts, sentinel checks, null counts, business logic range checks, date range verification |
| 6 | Analytical queries — revenue by item, month, day of week, location, payment method, and cross-tab analysis |
| 7 | Create clean export view `v_cafe_sales_clean` for Power BI connection |

### Why staging → clean table?

`Total Spent` was stored as VARCHAR containing literal text like 'ERROR' — MySQL cannot `ALTER` a column with non-numeric values directly to DECIMAL. A separate typed table allows the correct schema to be defined upfront with all casting handled safely in one `INSERT … SELECT`. The raw data is preserved intact throughout.

---

## Part 2 — Dashboard (Power BI)

The dashboard consists of three pages with consistent dark theme (`#1E1E1E` background), page navigation buttons, and synced slicers across all pages.

### Slicers (synced across all pages)
- Month
- Item
- Location

---

### Page 1 — Sales Overview

**KPIs:** Total Revenue · Total Transactions · Avg Order Value · Avg Quantity

**Visuals:**
- Monthly revenue trend line chart with average reference line
- Revenue by day of week horizontal bar chart
- Orders by location donut chart
- Payment method split donut chart
- Null values before cleaning bar chart — documents the data quality issues identified in the raw dataset

---

### Page 2 — Product Analysis

**KPIs:** Top Item by Revenue · Top Item by Volume · Highest Avg Price Item · Lowest Avg Price Item

**Visuals:**
- Revenue by item ranked horizontal bar chart
- Monthly sales trend per item line chart
- Item performance table with tier classification (High / Mid / Low) driven by DAX conditional formatting
- Volume vs avg order value scatter plot with quadrant reference lines — identifies star items, niche high-value items, and underperformers

---

### Page 3 — Location & Payment

**KPIs:** Takeaway Revenue · In-store Revenue · Top Payment Method · Digital Wallet Share %

**Visuals:**
- Takeaway vs in-store revenue by month clustered bar chart
- Payment method by location stacked bar chart
- Peak period heatmap matrix (Morning / Afternoon / Evening × day of week) with conditional color formatting
- Avg order value by payment method × location table
- Top item per location table

---

## Key Insights

- **Saturday is the highest revenue day** — nearly double Monday's revenue
- **Juice leads in both volume and revenue** across all locations and periods
- **Takeaway accounts for 52% of orders** but in-store customers spend slightly more per order regardless of payment method
- **Digital Wallet is growing** — 27% share with the highest year-on-year growth rate among payment methods
- **Salad has the highest unit price** ($5.00) but mid-range order volume — a niche high-value item
- **Cookie has the lowest revenue** despite being the cheapest item — low price does not drive enough volume to compensate

---

## How to Run

### MySQL

1. Open **MySQL Workbench** and connect to your local server
2. Create a new SQL tab and open `cafe_sales_cleaning.sql`
3. Run **Step 1** — creates the `cafe_sales` database and `raw_cafe_sales` staging table
4. Run **Step 2** — update the file path in `LOAD DATA INFILE` to where you saved `dirty_cafe_sales.csv` on your machine, then run to load the raw data into the staging table
5. Run **Step 3** — inserts all transaction IDs into the clean table as anchor rows. Confirm the row count check returns 10,000
6. Run **Step 3a** — cleans Item, Payment Method and Location columns. Confirm the mini-check returns 0 sentinel values remaining
7. Run **Step 3b** — casts Quantity and Price Per Unit to numeric types. Confirm min/max ranges look sensible (qty 1–5, price 1.00–5.00)
8. Run **Step 3c** — calculates Total Spent as `Quantity × Price Per Unit`. Confirm fill rate and value range in the mini-check
9. Run **Step 3d** — parses Transaction Date from TEXT to DATE. Confirm date range shows 2023 and null count is around 159
10. Run **Step 4** — populates enrichment columns (Month, Day of Week, Quarter, Is Weekend)
11. Run **Step 5** — execute all validation queries and confirm every expected result matches before moving to Power BI
12. Run **Step 6** — optional analytical queries to sense-check the data matches what you see in Power BI later
13. Run **Step 7** — creates the `v_cafe_sales_clean` view which Power BI connects to

### Power BI

1. Open **Power BI Desktop**
2. Home → **Get Data** → MySQL database
3. Enter your local server details and select the `v_cafe_sales_clean` view → click **Load**
4. Home → **Transform Data** → verify column types:
   - `transaction_date` → Date
   - `total_spent`, `price_per_unit` → Decimal Number
   - `quantity`, `month_num`, `quarter`, `is_weekend` → Whole Number
   - All text columns → Text
   - Close & Apply
5. Modeling → **New Table** → create the `_Measures` table and add all DAX measures
6. Modeling → **New Table** → create the `Data Quality` table using `DATATABLE()` DAX with the null counts from Step 5 validation
7. Modeling → **New Column** → add the `Day Sort` column and set `day_of_week` to Sort by Column → `day_sort`
8. Modeling → **New Column** → add the `Performance Tier`, `Tier Color`, and `Tier Font Color` columns for the product table
9. Build **Page 1** — Sales Overview with 4 KPI cards, line chart, bar chart, two donuts, and data quality bar chart
10. Build **Page 2** — Product Analysis with 6 KPI cards, ranked bar chart, trend line chart, performance table, and scatter plot
11. Build **Page 3** — Location & Payment with 4 KPI cards, clustered bar chart, stacked bar chart, heatmap matrix, and two tables
12. Insert navigation buttons on each page → Format → Action → Page Navigation → set destination per button
13. View → **Sync Slicers** → sync Month, Item and Location slicers across all three pages
14. File → **Save** as `Cafe_Sales_Dashboard.pbix`

---

## Project Structure

```
cafe-sales-analytics/
│
├── dirty_cafe_sales.csv          # Raw source data
├── cafe_sales_cleaning.sql       # Full MySQL cleaning pipeline
├── Cafe_Sales_Dashboard.pbix     # Power BI dashboard file
├── README.md                     # This file
└── screenshots/                  # Dashboard page screenshots
    ├── page1_sales_overview.png
    ├── page2_product_analysis.png
    └── page3_location_payment.png
```

---

## Screenshots

![image alt](https://github.com/dominicmwasya/Cafe_sales/blob/4bfb208cbd00ac9a5e7a4d8dd1863dbf96fc6b9d/Page%201%20.png)

![image alt](https://github.com/dominicmwasya/Cafe_sales/blob/4bfb208cbd00ac9a5e7a4d8dd1863dbf96fc6b9d/Page%202.png)

![image alt](https://github.com/dominicmwasya/Cafe_sales/blob/4bfb208cbd00ac9a5e7a4d8dd1863dbf96fc6b9d/Page%203.png)

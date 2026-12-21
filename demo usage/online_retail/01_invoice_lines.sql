CREATE SCHEMA IF NOT EXISTS raw;

CREATE TABLE IF NOT EXISTS raw.invoice_lines (
    invoice TEXT,
    stock_code TEXT,
    description TEXT,
    quantity INTEGER,
    invoice_date TIMESTAMP,
    price NUMERIC,
    customer_id TEXT,
    country TEXT
);

SELECT COUNT(*) AS existing_rows FROM raw.invoice_lines;

CREATE OR REPLACE VIEW raw.purchase_lines AS
SELECT TRIM(customer_id) AS customer_id,
       TRIM(invoice) AS invoice,
       invoice_date,
       stock_code,
       quantity,
       price,
       quantity * price AS line_amount
FROM raw.invoice_lines
WHERE TRIM(customer_id) <> ''
  AND TRIM(invoice) <> ''
  AND TRIM(invoice) NOT LIKE 'C%'
  AND invoice_date IS NOT NULL
  AND quantity > 0
  AND price > 0;

CREATE SCHEMA IF NOT EXISTS ml;

CREATE OR REPLACE VIEW ml.customer_observations AS
WITH calendar AS (
    SELECT d::date AS prediction_date
    FROM generate_series(
        TIMESTAMP '2011-05-01', TIMESTAMP '2011-11-01', INTERVAL '1 month'
    ) AS dates(d)
)
SELECT p.customer_id AS entity_id,
       c.prediction_date,
       BOOL_OR(p.invoice_date >= c.prediction_date)::integer AS target_30d
FROM calendar c
JOIN raw.purchase_lines p ON p.invoice_date < c.prediction_date + 30
GROUP BY p.customer_id, c.prediction_date
HAVING MIN(p.invoice_date) < c.prediction_date;

SELECT COUNT(*) AS observations,
       COUNT(DISTINCT entity_id) AS customers,
       SUM(target_30d) AS repeat_buyers_at_dates,
       ROUND(100.0 * AVG(target_30d), 2) AS positive_pct
FROM ml.customer_observations;

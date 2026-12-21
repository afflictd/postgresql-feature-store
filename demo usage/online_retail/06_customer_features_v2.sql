BEGIN;

CREATE FUNCTION public.calculate_customer_features_v2(p_date DATE)
RETURNS TABLE (
    entity_id TEXT,
    orders_30d BIGINT,
    spend_30d NUMERIC,
    items_30d BIGINT,
    days_since_last_purchase INTEGER,
    customer_age_days INTEGER,
    avg_order_value_90d NUMERIC
)
LANGUAGE SQL STABLE
AS $$
    SELECT customer_id,
           COUNT(DISTINCT invoice) FILTER (WHERE invoice_date >= p_date - 30),
           COALESCE(SUM(line_amount) FILTER (WHERE invoice_date >= p_date - 30), 0),
           COALESCE(SUM(quantity) FILTER (WHERE invoice_date >= p_date - 30), 0),
           p_date - MAX(invoice_date)::date,
           p_date - MIN(invoice_date)::date,
           ROUND(
               SUM(line_amount) FILTER (WHERE invoice_date >= p_date - 90)
               / NULLIF(COUNT(DISTINCT invoice) FILTER (WHERE invoice_date >= p_date - 90), 0),
               2
           )
    FROM raw.purchase_lines
    WHERE invoice_date < p_date
    GROUP BY customer_id;
$$;

CALL fs.register_version('customer_features', 2, 'public.calculate_customer_features_v2(date)');
CALL fs.describe_feature('customer_features', 2, 'orders_30d', 'Distinct orders in the previous 30 days');
CALL fs.describe_feature('customer_features', 2, 'spend_30d', 'Gross spending in the previous 30 days');
CALL fs.describe_feature('customer_features', 2, 'items_30d', 'Units purchased in the previous 30 days');
CALL fs.describe_feature('customer_features', 2, 'days_since_last_purchase', 'Days since the last purchase');
CALL fs.describe_feature('customer_features', 2, 'customer_age_days', 'Days since the first observed purchase');
CALL fs.describe_feature('customer_features', 2, 'avg_order_value_90d', 'Mean order total over 90 days, NULL without orders');
CALL fs.backfill('customer_features', 2, DATE '2011-05-01', DATE '2011-11-01', INTERVAL '1 month');
COMMIT;

WITH snapshots AS (
    SELECT v.version, h.entity_id, h.feature_date, h.features
    FROM fs.feature_history h
    JOIN fs.feature_versions v USING (version_id)
    JOIN fs.feature_sets s USING (set_id)
    WHERE s.name = 'customer_features'
      AND h.feature_date BETWEEN DATE '2011-05-01' AND DATE '2011-11-01'
)
SELECT COUNT(a.entity_id) AS v1_rows,
       COUNT(b.entity_id) AS v2_rows,
       COUNT(*) FILTER (WHERE a.features IS DISTINCT FROM (b.features - 'avg_order_value_90d')) AS mismatches,
       MAX(b.features ->> 'avg_order_value_90d') FILTER (
           WHERE b.entity_id = '12748.0' AND b.feature_date = DATE '2011-11-01'
       ) AS sample_avg
FROM (SELECT * FROM snapshots WHERE version = 1) a
FULL JOIN (SELECT * FROM snapshots WHERE version = 2) b USING (entity_id, feature_date);

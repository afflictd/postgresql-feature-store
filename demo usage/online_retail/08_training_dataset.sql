CREATE OR REPLACE VIEW ml.training_dataset AS
SELECT o.entity_id, o.prediction_date, h.feature_date,
       (h.features ->> 'orders_30d')::BIGINT AS orders_30d,
       (h.features ->> 'spend_30d')::NUMERIC AS spend_30d,
       (h.features ->> 'items_30d')::BIGINT AS items_30d,
       (h.features ->> 'days_since_last_purchase')::INTEGER AS days_since_last_purchase,
       (h.features ->> 'customer_age_days')::INTEGER AS customer_age_days,
       (h.features ->> 'avg_order_value_90d')::NUMERIC AS avg_order_value_90d,
       o.target_30d
FROM ml.customer_observations o
LEFT JOIN fs.get_historical_features_batch(
    'customer_features', 2, 'ml.customer_observations'::regclass
) h USING (entity_id, prediction_date);

SELECT COUNT(*) AS total_rows,
       COUNT(*) - COUNT(DISTINCT (entity_id, prediction_date)) AS duplicates,
       COUNT(*) FILTER (WHERE feature_date IS DISTINCT FROM prediction_date) AS snapshot_issues,
       SUM(target_30d) AS positives
FROM ml.training_dataset;

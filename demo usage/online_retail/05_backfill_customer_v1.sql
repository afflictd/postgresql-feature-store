CALL fs.backfill('customer_features', 1, DATE '2011-05-01',
                 DATE '2011-11-01', INTERVAL '1 month');

SELECT h.feature_date,
       m.row_count AS customers,
       h.entity_id,
       h.features ->> 'orders_30d' AS orders_30d,
       h.features ->> 'spend_30d' AS spend_30d
FROM fs.feature_history h
JOIN fs.materializations m USING (version_id, feature_date)
JOIN fs.feature_versions v USING (version_id)
JOIN fs.feature_sets s USING (set_id)
WHERE s.name = 'customer_features' AND v.version = 1
  AND h.entity_id = '12748.0'
  AND h.feature_date BETWEEN DATE '2011-05-01' AND DATE '2011-11-01'
ORDER BY h.feature_date;

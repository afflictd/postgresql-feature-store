BEGIN;

CALL fs.create_feature_set('customer_features', 'customer', 'Customer purchasing behavior');
CALL fs.register_version('customer_features', 1, 'public.calculate_customer_features_v1(date)');

CALL fs.describe_feature('customer_features', 1, 'orders_30d', 'Distinct orders in the previous 30 days');
CALL fs.describe_feature('customer_features', 1, 'spend_30d', 'Gross spending in the previous 30 days');
CALL fs.describe_feature('customer_features', 1, 'items_30d', 'Units purchased in the previous 30 days');
CALL fs.describe_feature('customer_features', 1, 'days_since_last_purchase', 'Days since the last purchase');
CALL fs.describe_feature('customer_features', 1, 'customer_age_days', 'Days since the first observed purchase');

CALL fs.materialize('customer_features', 1, DATE '2011-11-01');
COMMIT;

BEGIN;
CREATE ROLE fs_dashboard LOGIN;
ALTER ROLE fs_dashboard SET default_transaction_read_only = on;
GRANT CONNECT ON DATABASE feature_store_db TO fs_dashboard;
GRANT USAGE ON SCHEMA fs TO fs_dashboard;
GRANT SELECT ON fs.feature_sets, fs.feature_versions, fs.features,
    fs.materializations, fs.feature_history, fs.feature_online TO fs_dashboard;
GRANT EXECUTE ON FUNCTION fs.get_online_features(TEXT, INTEGER, TEXT, TEXT[]),
    fs.get_historical_features(TEXT, INTEGER, TEXT, DATE, TEXT[]) TO fs_dashboard;
COMMIT;

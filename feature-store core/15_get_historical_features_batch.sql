CREATE OR REPLACE FUNCTION fs.get_historical_features_batch(
    p_set_name TEXT,
    p_version INTEGER,
    p_observations REGCLASS,
    p_features TEXT[] DEFAULT NULL
)
RETURNS TABLE (entity_id TEXT, prediction_date DATE, feature_date DATE, features JSONB)
LANGUAGE plpgsql STABLE
AS $$
BEGIN
    RETURN QUERY EXECUTE format(
        'SELECT o.entity_id, o.prediction_date, h.feature_date, h.features
         FROM %s AS o
         LEFT JOIN LATERAL fs.get_historical_features(
             $1, $2, o.entity_id, o.prediction_date, $3
         ) AS h ON TRUE',
        p_observations
    ) USING p_set_name, p_version, p_features;
END;
$$;

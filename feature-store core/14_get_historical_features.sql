CREATE OR REPLACE FUNCTION fs.get_historical_features(
    p_set_name TEXT,
    p_version INTEGER,
    p_entity_id TEXT,
    p_prediction_date DATE,
    p_features TEXT[] DEFAULT NULL
)
RETURNS TABLE (entity_id TEXT, feature_date DATE, features JSONB)
LANGUAGE SQL STABLE
AS $$
    SELECT h.entity_id, h.feature_date,
           CASE WHEN p_features IS NULL THEN h.features
                ELSE COALESCE((
                    SELECT jsonb_object_agg(key, value)
                    FROM jsonb_each(h.features)
                    WHERE key = ANY(p_features)
                ), '{}'::jsonb)
           END
    FROM fs.feature_history h
    JOIN fs.feature_versions v ON v.version_id = h.version_id
    JOIN fs.feature_sets s ON s.set_id = v.set_id
    WHERE s.name = p_set_name
      AND v.version = p_version
      AND h.entity_id = p_entity_id
      AND h.feature_date <= p_prediction_date
    ORDER BY h.feature_date DESC
    LIMIT 1;
$$;

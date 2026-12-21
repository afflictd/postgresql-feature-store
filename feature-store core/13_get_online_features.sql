CREATE OR REPLACE FUNCTION fs.get_online_features(
    p_set_name TEXT,
    p_version INTEGER,
    p_entity_id TEXT,
    p_features TEXT[] DEFAULT NULL
)
RETURNS TABLE (entity_id TEXT, feature_date DATE, features JSONB)
LANGUAGE SQL STABLE
AS $$
    SELECT o.entity_id, o.feature_date,
           CASE WHEN p_features IS NULL THEN o.features
                ELSE COALESCE((
                    SELECT jsonb_object_agg(key, value)
                    FROM jsonb_each(o.features)
                    WHERE key = ANY(p_features)
                ), '{}'::jsonb)
           END
    FROM fs.feature_online o
    JOIN fs.feature_versions v ON v.version_id = o.version_id
    JOIN fs.feature_sets s ON s.set_id = v.set_id
    WHERE s.name = p_set_name
      AND v.version = p_version
      AND o.entity_id = p_entity_id;
$$;

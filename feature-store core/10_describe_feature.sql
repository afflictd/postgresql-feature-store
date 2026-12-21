CREATE OR REPLACE PROCEDURE fs.describe_feature(
    p_set_name TEXT,
    p_version INTEGER,
    p_feature_name TEXT,
    p_description TEXT
)
LANGUAGE plpgsql
AS $$
BEGIN
    UPDATE fs.features AS f
    SET description = p_description
    FROM fs.feature_versions AS v
    JOIN fs.feature_sets AS s ON s.set_id = v.set_id
    WHERE f.version_id = v.version_id
      AND s.name = p_set_name
      AND v.version = p_version
      AND f.name = p_feature_name;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Feature "%" not found in "%" version %',
            p_feature_name, p_set_name, p_version;
    END IF;
END;
$$;

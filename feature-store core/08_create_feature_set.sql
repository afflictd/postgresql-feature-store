CREATE OR REPLACE PROCEDURE fs.create_feature_set(
    p_name TEXT,
    p_entity TEXT,
    p_description TEXT DEFAULT NULL
)
LANGUAGE SQL
AS $$
    INSERT INTO fs.feature_sets (name, entity, description)
    VALUES (p_name, p_entity, p_description);
$$;

CREATE OR REPLACE PROCEDURE fs.materialize(
    p_set_name TEXT, p_version INTEGER, p_date DATE, p_force BOOLEAN DEFAULT FALSE
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_id INTEGER;
    v_schema TEXT;
    v_name TEXT;
    v_rows INTEGER;
    v_definition TEXT;
    v_oid OID;
BEGIN
    SELECT v.version_id, n.nspname, p.proname, v.function_definition, p.oid
    INTO v_id, v_schema, v_name, v_definition, v_oid
    FROM fs.feature_sets s
    JOIN fs.feature_versions v ON v.set_id = s.set_id
    JOIN pg_proc p ON p.oid = to_regprocedure(v.function_name)
    JOIN pg_namespace n ON n.oid = p.pronamespace
    WHERE s.name = p_set_name AND v.version = p_version
    FOR UPDATE OF v;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Version or function missing: % v%', p_set_name, p_version;
    END IF;
    IF v_definition IS DISTINCT FROM pg_get_functiondef(v_oid) THEN
        RAISE EXCEPTION 'Function definition changed: % v%', p_set_name, p_version;
    END IF;

    IF EXISTS (SELECT 1 FROM fs.materializations
               WHERE version_id = v_id AND feature_date = p_date) THEN
        IF p_force IS NOT TRUE THEN
            RAISE NOTICE 'Skipped existing snapshot: %', p_date;
            RETURN;
        END IF;
        DELETE FROM fs.feature_history WHERE version_id = v_id AND feature_date = p_date;
    END IF;

    EXECUTE format(
        'INSERT INTO fs.feature_history (version_id, entity_id, feature_date, features)
         SELECT $1, r.entity_id, $2, to_jsonb(r) - ''entity_id''
         FROM %I.%I($2) AS r', v_schema, v_name
    ) USING v_id, p_date;
    GET DIAGNOSTICS v_rows = ROW_COUNT;

    IF p_force THEN
        DELETE FROM fs.feature_online WHERE version_id = v_id;
    END IF;

    INSERT INTO fs.feature_online (version_id, entity_id, feature_date, features)
    SELECT DISTINCT ON (entity_id) version_id, entity_id, feature_date, features
    FROM fs.feature_history
    WHERE version_id = v_id AND (p_force OR feature_date = p_date)
    ORDER BY entity_id, feature_date DESC
    ON CONFLICT (version_id, entity_id) DO UPDATE
    SET feature_date = EXCLUDED.feature_date, features = EXCLUDED.features
    WHERE EXCLUDED.feature_date > fs.feature_online.feature_date;

    INSERT INTO fs.materializations (version_id, feature_date, row_count)
    VALUES (v_id, p_date, v_rows)
    ON CONFLICT (version_id, feature_date) DO UPDATE
    SET calculated_at = EXCLUDED.calculated_at, row_count = EXCLUDED.row_count;
END;
$$;

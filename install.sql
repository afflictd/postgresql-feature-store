BEGIN;

-- 01_schema.sql
CREATE SCHEMA IF NOT EXISTS fs;

-- 02_feature_sets.sql
CREATE TABLE IF NOT EXISTS fs.feature_sets (
    set_id INTEGER GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    name TEXT NOT NULL UNIQUE,
    entity TEXT NOT NULL,
    description TEXT
);

-- 03_feature_versions.sql
CREATE TABLE IF NOT EXISTS fs.feature_versions (
    version_id INTEGER GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    set_id INTEGER NOT NULL REFERENCES fs.feature_sets(set_id),
    version INTEGER NOT NULL CHECK (version > 0),
    function_name TEXT NOT NULL,
    function_definition TEXT NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    UNIQUE (set_id, version)
);

-- 04_features.sql
CREATE TABLE IF NOT EXISTS fs.features (
    feature_id INTEGER GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    version_id INTEGER NOT NULL REFERENCES fs.feature_versions(version_id),
    name TEXT NOT NULL,
    data_type TEXT NOT NULL,
    description TEXT,
    UNIQUE (version_id, name)
);

-- 05_feature_history.sql
CREATE TABLE IF NOT EXISTS fs.feature_history (
    version_id INTEGER NOT NULL REFERENCES fs.feature_versions(version_id),
    entity_id TEXT NOT NULL,
    feature_date DATE NOT NULL,
    features JSONB NOT NULL,
    PRIMARY KEY (version_id, entity_id, feature_date)
);

-- 06_feature_online.sql
CREATE TABLE IF NOT EXISTS fs.feature_online (
    version_id INTEGER NOT NULL REFERENCES fs.feature_versions(version_id),
    entity_id TEXT NOT NULL,
    feature_date DATE NOT NULL,
    features JSONB NOT NULL,
    PRIMARY KEY (version_id, entity_id)
);

-- 07_materializations.sql
CREATE TABLE IF NOT EXISTS fs.materializations (
    version_id INTEGER NOT NULL REFERENCES fs.feature_versions(version_id),
    feature_date DATE NOT NULL,
    calculated_at TIMESTAMPTZ NOT NULL DEFAULT clock_timestamp(),
    row_count INTEGER NOT NULL CHECK (row_count >= 0),
    PRIMARY KEY (version_id, feature_date)
);

-- 08_create_feature_set.sql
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

-- 09_register_version.sql
CREATE OR REPLACE PROCEDURE fs.register_version(
    p_set_name TEXT,
    p_version INTEGER,
    p_function_name TEXT
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_set_id INTEGER;
    v_version_id INTEGER;
    v_function pg_proc%ROWTYPE;
BEGIN
    SELECT set_id INTO v_set_id
    FROM fs.feature_sets
    WHERE name = p_set_name;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Feature set "%" does not exist', p_set_name;
    END IF;

    SELECT * INTO v_function
    FROM pg_proc
    WHERE oid = to_regprocedure(p_function_name);

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Routine "%" does not exist', p_function_name;
    END IF;

    IF v_function.prokind <> 'f' THEN
        RAISE EXCEPTION '"%" must be a function', p_function_name;
    END IF;

    IF v_function.pronargs <> 1
       OR v_function.proallargtypes[1] IS DISTINCT FROM 'date'::regtype THEN
        RAISE EXCEPTION 'Expected one DATE parameter';
    END IF;

    IF v_function.proargmodes[2] IS DISTINCT FROM 't' THEN
        RAISE EXCEPTION 'Expected RETURNS TABLE';
    END IF;

    IF v_function.proargnames[2] IS DISTINCT FROM 'entity_id'
       OR v_function.proallargtypes[2] IS DISTINCT FROM 'text'::regtype THEN
        RAISE EXCEPTION 'First column must be entity_id TEXT';
    END IF;

    IF v_function.proargmodes[3] IS DISTINCT FROM 't' THEN
        RAISE EXCEPTION 'Expected at least one feature';
    END IF;

    INSERT INTO fs.feature_versions (
        set_id, version, function_name, function_definition
    )
    VALUES (
        v_set_id, p_version, p_function_name, pg_get_functiondef(v_function.oid)
    )
    RETURNING version_id INTO v_version_id;

    INSERT INTO fs.features (version_id, name, data_type)
    SELECT v_version_id,
           v_function.proargnames[i],
           format_type(v_function.proallargtypes[i], NULL)
    FROM generate_subscripts(v_function.proargnames, 1) AS positions(i)
    WHERE v_function.proargmodes[i] = 't'
      AND v_function.proargnames[i] <> 'entity_id';
END;
$$;

-- 10_describe_feature.sql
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

-- 11_materialize.sql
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

-- 12_backfill.sql
CREATE OR REPLACE PROCEDURE fs.backfill(
    p_set_name TEXT,
    p_version INTEGER,
    p_start DATE,
    p_end DATE,
    p_step INTERVAL,
    p_force BOOLEAN DEFAULT FALSE
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_date DATE := p_start;
    v_next DATE;
BEGIN
    IF p_start IS NULL OR p_end IS NULL OR p_start > p_end THEN
        RAISE EXCEPTION 'Expected a start date on or before the end date';
    END IF;

    WHILE v_date <= p_end LOOP
        v_next := (v_date + p_step)::DATE;
        IF v_next IS NULL OR v_next <= v_date THEN
            RAISE EXCEPTION 'Step must advance the date from %', v_date;
        END IF;

        CALL fs.materialize(p_set_name, p_version, v_date, p_force);
        v_date := v_next;
    END LOOP;
END;
$$;

-- 13_get_online_features.sql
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

-- 14_get_historical_features.sql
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

-- 15_get_historical_features_batch.sql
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

COMMIT;

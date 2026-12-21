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

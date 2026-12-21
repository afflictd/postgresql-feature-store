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

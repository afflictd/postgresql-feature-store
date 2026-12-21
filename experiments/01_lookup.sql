DO $$
DECLARE
    customer CONSTANT TEXT := '12748.0';
    snapshot CONSTANT DATE := DATE '2011-12-01';
    methods TEXT[] := ARRAY['calculate_v2', 'history', 'online'];
    method INTEGER;
    started TIMESTAMPTZ;
    elapsed_ms NUMERIC;
    result JSONB;
    expected JSONB;
    actual_date DATE;
    summary RECORD;
BEGIN
    CREATE TEMP TABLE timings (source_name TEXT, ms NUMERIC) ON COMMIT DROP;

    FOR trial IN 0..15 LOOP
        FOR position_index IN 0..2 LOOP
            method := 1 + (trial + position_index) % 3;
            started := clock_timestamp();
            CASE method
                WHEN 1 THEN
                    SELECT snapshot, to_jsonb(r) - 'entity_id'
                    INTO STRICT actual_date, result
                    FROM public.calculate_customer_features_v2(snapshot) r
                    WHERE r.entity_id = customer;
                WHEN 2 THEN
                    SELECT feature_date, features INTO STRICT actual_date, result
                    FROM fs.get_historical_features('customer_features', 2, customer, snapshot);
                WHEN 3 THEN
                    SELECT feature_date, features INTO STRICT actual_date, result
                    FROM fs.get_online_features('customer_features', 2, customer);
            END CASE;
            elapsed_ms := EXTRACT(EPOCH FROM clock_timestamp() - started) * 1000;

            IF trial = 0 AND method = 1 THEN
                expected := result;
            END IF;
            IF actual_date IS DISTINCT FROM snapshot OR result IS DISTINCT FROM expected THEN
                RAISE EXCEPTION 'Different date or features for %', methods[method];
            END IF;
            IF trial > 0 THEN
                INSERT INTO timings VALUES (methods[method], elapsed_ms);
            END IF;
        END LOOP;
    END LOOP;

    FOR summary IN
        SELECT source_name, count(*) AS runs,
               percentile_disc(0.5) WITHIN GROUP (ORDER BY ms) AS median_ms,
               min(ms) AS min_ms, max(ms) AS max_ms
        FROM timings GROUP BY source_name ORDER BY source_name
    LOOP
        RAISE NOTICE '% | n=% | median=% ms | min=% ms | max=% ms',
            summary.source_name, summary.runs, round(summary.median_ms, 3),
            round(summary.min_ms, 3), round(summary.max_ms, 3);
    END LOOP;
END;
$$;

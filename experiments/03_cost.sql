BEGIN;
DO $$
DECLARE
    started TIMESTAMPTZ;
    elapsed_ms NUMERIC;
    vectors BIGINT;
    payload BIGINT;
BEGIN
    RAISE NOTICE 'Allocated bytes including indexes, all versions: history=%, online=%, materializations=%',
        pg_total_relation_size('fs.feature_history'),
        pg_total_relation_size('fs.feature_online'),
        pg_total_relation_size('fs.materializations');

    -- A new set avoids overwriting the original snapshots or triggering forced refresh.
    CALL fs.create_feature_set('bench_cost_v2', 'customer');
    CALL fs.register_version('bench_cost_v2', 2, 'public.calculate_customer_features_v2(date)');

    started := clock_timestamp();
    CALL fs.backfill('bench_cost_v2', 2, DATE '2011-05-01', DATE '2011-11-01', INTERVAL '1 month');
    elapsed_ms := EXTRACT(EPOCH FROM clock_timestamp() - started) * 1000;

    SELECT count(*), sum(pg_column_size(h.features))
    INTO vectors, payload
    FROM fs.feature_history h
    JOIN fs.feature_versions v USING (version_id)
    JOIN fs.feature_sets s USING (set_id)
    WHERE s.name = 'bench_cost_v2' AND v.version = 2;
    IF vectors <> 36285 THEN
        RAISE EXCEPTION 'Unexpected vector count: %', vectors;
    END IF;
    RAISE NOTICE 'Backfill: % ms | vectors: % | history JSONB bytes: %',
        round(elapsed_ms, 3), vectors, payload;
END;
$$;
ROLLBACK;

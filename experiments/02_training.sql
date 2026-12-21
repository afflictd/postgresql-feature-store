DO $$
DECLARE
    started TIMESTAMPTZ;
    elapsed_ms NUMERIC;
    direct BOOLEAN;
    summary RECORD;
BEGIN
    CREATE TEMP TABLE bench_obs ON COMMIT DROP AS
        SELECT * FROM ml.customer_observations;
    IF (SELECT count(*) FROM bench_obs) <> 36285 THEN
        RAISE EXCEPTION 'Expected 36285 observations';
    END IF;
    ANALYZE bench_obs;
    CREATE TEMP TABLE bench_direct (LIKE ml.training_dataset) ON COMMIT DROP;
    CREATE TEMP TABLE bench_store (LIKE ml.training_dataset) ON COMMIT DROP;
    CREATE TEMP TABLE bench_times (method TEXT, ms NUMERIC) ON COMMIT DROP;

    FOR trial IN 0..6 LOOP
        FOR turn IN 0..1 LOOP
            direct := (trial + turn) % 2 = 0;
            IF turn = 0 THEN
                TRUNCATE pg_temp.bench_direct, pg_temp.bench_store;
            END IF;
            started := clock_timestamp();
            IF direct THEN
                INSERT INTO bench_direct
                WITH calculated AS MATERIALIZED (
                    SELECT d.prediction_date, f.*
                    FROM (SELECT DISTINCT prediction_date FROM bench_obs) d
                    CROSS JOIN LATERAL public.calculate_customer_features_v2(d.prediction_date) f
                )
                SELECT o.entity_id, o.prediction_date, c.prediction_date,
                       c.orders_30d, c.spend_30d, c.items_30d, c.days_since_last_purchase,
                       c.customer_age_days, c.avg_order_value_90d, o.target_30d
                FROM bench_obs o LEFT JOIN calculated c USING (entity_id, prediction_date);
            ELSE
                INSERT INTO bench_store
                SELECT o.entity_id, o.prediction_date, h.feature_date,
                       (h.features ->> 'orders_30d')::BIGINT,
                       (h.features ->> 'spend_30d')::NUMERIC,
                       (h.features ->> 'items_30d')::BIGINT,
                       (h.features ->> 'days_since_last_purchase')::INTEGER,
                       (h.features ->> 'customer_age_days')::INTEGER,
                       (h.features ->> 'avg_order_value_90d')::NUMERIC, o.target_30d
                FROM bench_obs o LEFT JOIN fs.get_historical_features_batch(
                    'customer_features', 2, 'pg_temp.bench_obs'
                ) h USING (entity_id, prediction_date);
            END IF;
            elapsed_ms := EXTRACT(EPOCH FROM clock_timestamp() - started) * 1000;
            IF trial > 0 THEN
                INSERT INTO bench_times VALUES (CASE WHEN direct THEN 'direct' ELSE 'batch' END, elapsed_ms);
            END IF;
        END LOOP;
        IF (SELECT count(feature_date) FROM bench_direct) <> 36285 OR EXISTS (
            (TABLE bench_direct EXCEPT ALL TABLE bench_store)
            UNION ALL
            (TABLE bench_store EXCEPT ALL TABLE bench_direct)
        ) THEN
            RAISE EXCEPTION 'Dataset mismatch in round %', trial;
        END IF;
    END LOOP;
    RAISE NOTICE 'PASS: 36285 matching rows';
    FOR summary IN
        SELECT method, count(*) AS runs, percentile_cont(0.5) WITHIN GROUP (ORDER BY ms) AS median_ms,
               min(ms) AS min_ms, max(ms) AS max_ms FROM bench_times GROUP BY method
    LOOP
        RAISE NOTICE '% | n=% | median=% ms | min=% ms | max=% ms',
            summary.method, summary.runs, round(summary.median_ms::numeric, 3),
            round(summary.min_ms, 3), round(summary.max_ms, 3);
    END LOOP;
END;
$$;

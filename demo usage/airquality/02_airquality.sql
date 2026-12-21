BEGIN;
CREATE TEMP TABLE air_readings (
    row_id INTEGER, ozone INTEGER, solar INTEGER, wind NUMERIC,
    temp_f INTEGER, month_no INTEGER, day_no INTEGER
);
COPY air_readings FROM 'C:/Temp/airquality.csv' CSV HEADER;

CREATE FUNCTION public.demo_air_features(p_date DATE)
RETURNS TABLE (entity_id TEXT, ozone_avg_7d NUMERIC, ozone_days_7d BIGINT, max_temp_f_7d INTEGER)
LANGUAGE SQL AS $$
    SELECT 'NYC'::TEXT, ROUND(AVG(ozone), 2), COUNT(ozone), MAX(temp_f)
    FROM pg_temp.air_readings
    WHERE make_date(1973, month_no, day_no) >= p_date - 7
      AND make_date(1973, month_no, day_no) < p_date
    HAVING COUNT(*) > 0;
$$;

CALL fs.create_feature_set('demo_air', 'city');
CALL fs.register_version('demo_air', 1, 'public.demo_air_features(date)');
CALL fs.backfill('demo_air', 1, '1973-05-08', '1973-05-09', INTERVAL '1 day');

DO $$
DECLARE
    history_values JSONB;
    online_values JSONB;
BEGIN
    SELECT features INTO STRICT history_values
    FROM fs.get_historical_features('demo_air', 1, 'NYC', '1973-05-08');
    SELECT features INTO STRICT online_values
    FROM fs.get_online_features('demo_air', 1, 'NYC');

    IF (SELECT COUNT(*) FROM air_readings) <> 153
       OR history_values IS DISTINCT FROM '{"ozone_avg_7d":26.33,"ozone_days_7d":6,"max_temp_f_7d":74}'::JSONB
       OR online_values IS DISTINCT FROM '{"ozone_avg_7d":22.67,"ozone_days_7d":6,"max_temp_f_7d":74}'::JSONB THEN
        RAISE EXCEPTION 'Unexpected air data: %, %', history_values, online_values;
    END IF;
    RAISE NOTICE 'PASS: airquality, history = %, online = %', history_values, online_values;
END;
$$;
ROLLBACK;

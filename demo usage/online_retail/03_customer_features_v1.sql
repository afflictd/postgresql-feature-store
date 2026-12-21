CREATE OR REPLACE FUNCTION public.calculate_customer_features_v1(p_date DATE)
RETURNS TABLE (
    entity_id TEXT,
    orders_30d BIGINT,
    spend_30d NUMERIC,
    items_30d BIGINT,
    days_since_last_purchase INTEGER,
    customer_age_days INTEGER
)
LANGUAGE SQL STABLE
AS $$
    SELECT customer_id,
           COUNT(DISTINCT invoice) FILTER (WHERE invoice_date >= p_date - 30),
           COALESCE(SUM(line_amount) FILTER (WHERE invoice_date >= p_date - 30), 0),
           COALESCE(SUM(quantity) FILTER (WHERE invoice_date >= p_date - 30), 0),
           p_date - MAX(invoice_date)::date,
           p_date - MIN(invoice_date)::date
    FROM raw.purchase_lines
    WHERE invoice_date < p_date
    GROUP BY customer_id;
$$;

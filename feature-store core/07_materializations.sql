CREATE TABLE IF NOT EXISTS fs.materializations (
    version_id INTEGER NOT NULL REFERENCES fs.feature_versions(version_id),
    feature_date DATE NOT NULL,
    calculated_at TIMESTAMPTZ NOT NULL DEFAULT clock_timestamp(),
    row_count INTEGER NOT NULL CHECK (row_count >= 0),
    PRIMARY KEY (version_id, feature_date)
);

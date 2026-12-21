CREATE TABLE IF NOT EXISTS fs.feature_history (
    version_id INTEGER NOT NULL REFERENCES fs.feature_versions(version_id),
    entity_id TEXT NOT NULL,
    feature_date DATE NOT NULL,
    features JSONB NOT NULL,
    PRIMARY KEY (version_id, entity_id, feature_date)
);

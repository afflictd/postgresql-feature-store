CREATE TABLE IF NOT EXISTS fs.features (
    feature_id INTEGER GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    version_id INTEGER NOT NULL REFERENCES fs.feature_versions(version_id),
    name TEXT NOT NULL,
    data_type TEXT NOT NULL,
    description TEXT,
    UNIQUE (version_id, name)
);

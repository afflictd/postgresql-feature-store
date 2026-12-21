CREATE TABLE IF NOT EXISTS fs.feature_versions (
    version_id INTEGER GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    set_id INTEGER NOT NULL REFERENCES fs.feature_sets(set_id),
    version INTEGER NOT NULL CHECK (version > 0),
    function_name TEXT NOT NULL,
    function_definition TEXT NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    UNIQUE (set_id, version)
);

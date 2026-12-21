import os
import sys
import tomllib
from getpass import getpass
from pathlib import Path

import numpy as np
import pandas as pd
import psycopg

CONFIG = Path(__file__).resolve().parents[1] / "config" / "ml.toml"


def connect_db(database: dict) -> psycopg.Connection:
    options = {}
    for key, value in database.items():
        options[key] = os.getenv("PG" + key.upper(), value)

    # Let PostgreSQL try saved credentials before asking for a password.
    try:
        return psycopg.connect(**options, connect_timeout=5)
    except psycopg.OperationalError as error:
        if "no password supplied" not in str(error).lower() or not os.isatty(0):
            raise
    return _connect_with_password(options)


def _connect_with_password(options: dict) -> psycopg.Connection:
    server = f"{options['host']}:{options['port']}"
    target = f"{options['user']}@{server}/{options['dbname']}"
    for attempt in range(2):
        password = getpass(f"PostgreSQL password for {target}: ")
        if not password:
            raise SystemExit("No password entered. Connection cancelled.")
        try:
            return psycopg.connect(**options, password=password, connect_timeout=5)
        except psycopg.errors.ConnectionTimeout:
            raise SystemExit(f"PostgreSQL connection timed out: {target}") from None
        except psycopg.OperationalError:
            if attempt == 0:
                print(
                    "Connection failed. Check the password and keyboard layout, then retry.",
                    file=sys.stderr,
                )

    raise SystemExit(
        f"Cannot connect to {target}. Check credentials and server settings."
    )


def validate_data(data: pd.DataFrame, config: dict) -> None:
    """Check the training columns, customer snapshots and feature values."""
    features = config["model"]["features"]
    keys = ["entity_id", "prediction_date"]
    metadata = keys + ["feature_date", "target_30d"]
    columns = features + metadata

    if len(columns) != len(set(columns)):
        raise ValueError("Duplicate feature or metadata used as a model input")
    missing = set(columns) - set(data.columns)
    if missing:
        raise ValueError(f"Missing columns: {sorted(missing)}")

    customer_ids = data["entity_id"].astype(str).str.strip()
    if data[keys].isna().any().any() or (customer_ids == "").any():
        raise ValueError("Missing customer or prediction date")
    if data.duplicated(keys).any():
        raise ValueError("Duplicate customer and prediction date")

    _validate_dates(data, config["split"])
    if not data["target_30d"].isin([0, 1]).all():
        raise ValueError("Invalid target_30d")

    nullable = config["dataset"]["nullable"]
    required = [name for name in features if name not in nullable]
    if data[required].isna().any().any():
        raise ValueError("Missing required feature values")
    values = data[features].astype(float).to_numpy()
    if np.isinf(values).any():
        raise ValueError("Infinite feature values")


def _validate_dates(data: pd.DataFrame, split: dict) -> None:
    dates = pd.to_datetime(data["prediction_date"])
    snapshots = pd.to_datetime(data["feature_date"])
    if snapshots.isna().any() or (dates != snapshots).any():
        raise ValueError("Missing or mismatched feature snapshot")

    calendar = pd.date_range(split["start"], split["end"], freq="MS", inclusive="left")
    if set(dates) != set(calendar):
        raise ValueError("Missing or unexpected monthly snapshot dates")


def load_data(config: dict) -> pd.DataFrame:
    with connect_db(config["database"]) as conn, conn.cursor() as cursor:
        cursor.execute(
            "SELECT * FROM ml.training_dataset ORDER BY prediction_date, entity_id"
        )
        columns = [column.name for column in cursor.description]
        data = pd.DataFrame(cursor.fetchall(), columns=columns)

    validate_data(data, config)
    return data


def split_data(data: pd.DataFrame, config: dict) -> dict[str, pd.DataFrame]:
    start = pd.Timestamp(config["start"])
    validation = pd.Timestamp(config["validation"])
    test = pd.Timestamp(config["test"])
    end = pd.Timestamp(config["end"])
    horizon = pd.Timedelta(days=config["horizon_days"])
    if horizon.days <= 0 or not (start < validation < test < end):
        raise ValueError("Invalid split boundaries or horizon")

    dates = pd.to_datetime(data["prediction_date"])
    label_end = dates + horizon
    periods = {
        "train": (start, validation),
        "validation": (validation, test),
        "test": (test, end),
    }
    parts = {}
    for name, (first_day, limit) in periods.items():
        # A label must be fully observable before the next partition starts.
        in_period = (dates >= first_day) & (label_end <= limit)
        parts[name] = data.loc[in_period].copy()
        if parts[name].empty:
            raise ValueError(f"Empty partition: {name}")
    return parts


if __name__ == "__main__":
    config = tomllib.loads(CONFIG.read_text(encoding="utf-8"))
    data = load_data(config)
    print(f"Validated: {len(data)} observations")
    parts = split_data(data, config["split"])
    for name, part in parts.items():
        print(name, len(part), "positives:", int(part["target_30d"].sum()))
    included = sum(len(part) for part in parts.values())
    print("Excluded:", len(data) - included)

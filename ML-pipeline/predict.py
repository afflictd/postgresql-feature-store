import argparse
import tomllib
from datetime import date

import joblib
import pandas as pd

from .dataset import CONFIG, connect_db


def score(bundle: dict, row: tuple | None, expected: date) -> tuple[float, int]:
    if row is None:
        raise ValueError("Customer not found in the online store")
    snapshot, values = row
    if snapshot != expected:
        raise ValueError(f"Expected snapshot {expected}, got {snapshot}")
    columns = bundle["features"]
    missing = set(columns) - values.keys()
    if missing:
        raise ValueError(f"Missing features: {sorted(missing)}")
    data = pd.DataFrame([values], columns=columns).astype(float)
    probability = float(bundle["model"].predict_proba(data)[0, 1])
    return probability, int(probability >= bundle["threshold"])


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("customer_id")
    parser.add_argument("--date", type=date.fromisoformat, required=True)
    args = parser.parse_args()
    config = tomllib.loads(CONFIG.read_text(encoding="utf-8"))
    bundle = joblib.load(CONFIG.parents[1] / config["output"]["model"])
    with connect_db(config["database"]) as conn:
        row = conn.execute(
            "SELECT feature_date, features FROM fs.get_online_features(%s, %s, %s)",
            (bundle["feature_set"], bundle["version"], args.customer_id),
        ).fetchone()
    try:
        probability, label = score(bundle, row, args.date)
    except ValueError as error:
        raise SystemExit(str(error)) from None
    print(f"Customer: {args.customer_id} | Snapshot: {args.date}")
    print(f"Repeat purchase probability: {probability:.2%}")
    print(f"Threshold: {bundle['threshold']:.4f} | Prediction: {label}")


if __name__ == "__main__":
    main()

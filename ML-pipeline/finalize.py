import tomllib
from pathlib import Path

import joblib
import pandas as pd

from .dataset import CONFIG, load_data, split_data
from .train import evaluate
from .tune import best_threshold, fit_boosting


def finalize(parts: dict[str, pd.DataFrame], config: dict, path: Path) -> dict:
    model = fit_boosting(parts["train"], config)
    features = config["model"]["features"]
    validation = parts["validation"]
    scores = model.predict_proba(validation[features].astype(float))[:, 1]
    # Reproduce the exact validation cutoff rather than the rounded display value.
    threshold = best_threshold(validation["target_30d"], scores)
    settings = {**config["model"], "threshold": threshold}
    metrics = evaluate(model, parts["test"], settings)
    path.parent.mkdir(parents=True, exist_ok=True)
    joblib.dump(
        {
            "model": model,
            "threshold": threshold,
            "features": features,
            "feature_set": "customer_features",
            "version": 2,
            "split": config["split"],
            "test_metrics": metrics,
        },
        path,
    )
    return {"Threshold": threshold, **metrics}


if __name__ == "__main__":
    config = tomllib.loads(CONFIG.read_text(encoding="utf-8"))
    parts = split_data(load_data(config), config["split"])
    path = CONFIG.parents[1] / config["output"]["model"]
    results = finalize(parts, config, path)
    print(f"Test | Boosting | rows: {len(parts['test'])}")
    for name, value in results.items():
        print(f"{name}: {value:.4f}")
    print(f"Saved: {path}")

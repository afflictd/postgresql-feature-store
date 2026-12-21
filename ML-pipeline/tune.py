import random
import tomllib

import numpy as np
import pandas as pd
from sklearn.ensemble import HistGradientBoostingClassifier
from sklearn.metrics import precision_recall_curve
from sklearn.pipeline import Pipeline, make_pipeline

from .dataset import CONFIG, load_data, split_data
from .train import evaluate, fit_model


def best_threshold(y: pd.Series, scores: np.ndarray) -> float:
    precision, recall, thresholds = precision_recall_curve(y, scores)
    # The last point has no threshold.
    p, r = precision[:-1], recall[:-1]
    f1 = np.divide(2 * p * r, p + r, out=np.zeros_like(p), where=p + r > 0)
    return float(thresholds[f1.argmax()])


def fit_boosting(train: pd.DataFrame, config: dict) -> Pipeline:
    settings = config["model"]
    columns = settings["features"]
    random.seed(settings["seed"])
    np.random.seed(settings["seed"])
    boosting = make_pipeline(
        HistGradientBoostingClassifier(
            random_state=settings["seed"], **config["boosting"]
        )
    )
    return boosting.fit(train[columns].astype(float), train["target_30d"])


def compare_models(
    train: pd.DataFrame, validation: pd.DataFrame, config: dict
) -> pd.DataFrame:
    settings = config["model"]
    columns = settings["features"]
    baseline = fit_model(train, settings)
    boosting = fit_boosting(train, config)
    results = {}
    for name, model in [("Logistic", baseline), ("Boosting", boosting)]:
        scores = model.predict_proba(validation[columns].astype(float))[:, 1]
        threshold = best_threshold(validation["target_30d"], scores)
        for label, value in [("default", settings["threshold"]), ("tuned", threshold)]:
            metrics = evaluate(model, validation, {**settings, "threshold": value})
            results[f"{name} {label}"] = {"Threshold": value, **metrics}
    return pd.DataFrame.from_dict(results, orient="index").drop(columns="Positive rate")


if __name__ == "__main__":
    config = tomllib.loads(CONFIG.read_text(encoding="utf-8"))
    parts = split_data(load_data(config), config["split"])
    print("Validation | customer_features v2")
    print(
        compare_models(parts["train"], parts["validation"], config).to_string(
            float_format="{:.4f}".format
        )
    )

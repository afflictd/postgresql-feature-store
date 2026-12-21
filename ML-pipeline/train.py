import random
import tomllib

import numpy as np
import pandas as pd
from sklearn.impute import SimpleImputer
from sklearn.linear_model import LogisticRegression
from sklearn.metrics import (
    average_precision_score,
    precision_recall_fscore_support,
    roc_auc_score,
)
from sklearn.pipeline import Pipeline, make_pipeline
from sklearn.preprocessing import StandardScaler

from .dataset import CONFIG, load_data, split_data


def fit_model(train: pd.DataFrame, settings: dict) -> Pipeline:
    seed = settings["seed"]
    random.seed(seed)
    np.random.seed(seed)
    model = make_pipeline(
        SimpleImputer(strategy="median", add_indicator=True),
        StandardScaler(),
        LogisticRegression(
            alpha=settings["alpha"], max_iter=settings["max_iter"], random_state=seed
        ),
    )
    return model.fit(train[settings["features"]].astype(float), train["target_30d"])


def evaluate(model: Pipeline, data: pd.DataFrame, settings: dict) -> dict[str, float]:
    y = data["target_30d"]
    scores = model.predict_proba(data[settings["features"]].astype(float))[:, 1]
    predictions = scores >= settings["threshold"]
    precision, recall, f1, _ = precision_recall_fscore_support(
        y, predictions, average="binary", zero_division=0
    )
    return {
        "Positive rate": y.mean(),
        "ROC-AUC": roc_auc_score(y, scores),
        "Average Precision": average_precision_score(y, scores),
        "Precision": precision,
        "Recall": recall,
        "F1": f1,
    }


if __name__ == "__main__":
    config = tomllib.loads(CONFIG.read_text(encoding="utf-8"))
    settings = config["model"]
    parts = split_data(load_data(config), config["split"])
    model = fit_model(parts["train"], settings)
    print(f"Validation | Logistic regression | threshold={settings['threshold']}")
    for name, value in evaluate(model, parts["validation"], settings).items():
        print(f"{name}: {value:.4f}")

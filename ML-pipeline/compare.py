import tomllib

import pandas as pd

from .dataset import CONFIG, load_data, split_data
from .train import evaluate, fit_model


def compare(parts: dict[str, pd.DataFrame], config: dict) -> pd.DataFrame:
    full = config["model"]
    reduced = full["features"].copy()
    reduced.remove(config["comparison"]["omit"])
    results = {}
    for label, settings in [
        ("without", {**full, "features": reduced}),
        ("with", full),
    ]:
        model = fit_model(parts["train"], settings)
        results[label] = evaluate(model, parts["validation"], settings)
    scores = pd.DataFrame(results)
    scores["delta"] = scores["with"] - scores["without"]
    return scores


if __name__ == "__main__":
    config = tomllib.loads(CONFIG.read_text(encoding="utf-8"))
    parts = split_data(load_data(config), config["split"])
    print("Validation |", config["comparison"]["omit"])
    print(compare(parts, config).to_string(float_format="{:.4f}".format))

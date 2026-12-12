"""Export selected scikit-learn models to portable JSON for phone inference."""

import json
import math
from pathlib import Path

import joblib

from api.server import EVALUATION, HORIZONS


ROOT = Path(__file__).resolve().parents[1]
DESTINATION = ROOT / "public_api/models"


def export_hgb(model):
    trees = []
    for iteration in model._predictors:
        for predictor in iteration:
            nodes = []
            for node in predictor.nodes:
                if node["is_categorical"]:
                    raise ValueError("Categorical tree splits are not supported.")
                nodes.append([
                    float(node["value"]),
                    int(node["feature_idx"]),
                    float(node["num_threshold"]),
                    int(node["left"]),
                    int(node["right"]),
                    bool(node["missing_go_to_left"]),
                    bool(node["is_leaf"]),
                ])
            trees.append(nodes)
    return {"type": "hist_gradient_boosting", "baseline": float(model._baseline_prediction.ravel()[0]), "trees": trees}


def export_selected(horizon):
    pipeline = joblib.load(EVALUATION / f"training/selected_{horizon}h.joblib")
    pre = pipeline.named_steps["pre"]
    name, transformer, columns = pre.transformers_[0]
    if name != "num":
        raise ValueError("Unexpected numeric preprocessing pipeline.")
    imputer = transformer.named_steps["impute"]
    scaler = transformer.named_steps.get("scale")
    station = pre.named_transformers_["station"]
    model = pipeline.named_steps["model"]
    if hasattr(model, "_predictors"):
        estimator = export_hgb(model)
    else:
        estimator = {
            "type": "linear",
            "intercept": float(model.intercept_),
            "coefficients": [float(value) for value in model.coef_],
        }
    bundle = joblib.load(EVALUATION / f"evaluation/adaptive_interval_{horizon}h.joblib")
    return {
        "horizon_hours": horizon,
        "name": json.loads((EVALUATION / "training/model_metadata.json").read_text())["winners"][str(horizon)],
        "raw_feature_names": [name for name in json.loads((EVALUATION / "feature_schema.json").read_text())["features"] if name != "Location"],
        "numeric_columns": list(columns),
        "impute": [float(value) for value in imputer.statistics_],
        "mean": [float(value) for value in scaler.mean_] if scaler is not None else None,
        "scale": [float(value) for value in scaler.scale_] if scaler is not None else None,
        "stations": [str(value) for value in station.categories_[0]],
        "estimator": estimator,
        "interval": {
            "floor": float(bundle["floor"]),
            "q": float(bundle["q"]),
            "alpha": float(bundle["alpha"]),
            "scale_model": export_hgb(bundle["scale_model"]),
        },
    }


def evaluate_hgb(model, features):
    value = model["baseline"]
    for tree in model["trees"]:
        index = 0
        while True:
            node = tree[index]
            if node[6]:
                value += node[0]
                break
            feature = features[node[1]]
            if feature is None or math.isnan(feature):
                index = node[3] if node[5] else node[4]
            else:
                index = node[3] if feature <= node[2] else node[4]
    return value


def evaluate_portable(bundle, station, timestamp, values):
    raw = dict(zip(bundle["raw_feature_names"], values))
    numeric = []
    for index, name in enumerate(bundle["numeric_columns"]):
        value = raw[name]
        if value is None or not math.isfinite(value):
            value = bundle["impute"][index]
        if bundle["scale"] is not None:
            value = (value - bundle["mean"][index]) / bundle["scale"][index]
        numeric.append(value)
    prepared = numeric + [1.0 if station == category else 0.0 for category in bundle["stations"]]
    estimator = bundle["estimator"]
    if estimator["type"] == "linear":
        prediction = estimator["intercept"] + sum(a * b for a, b in zip(prepared, estimator["coefficients"]))
    else:
        prediction = evaluate_hgb(estimator, prepared)
    prediction = max(0.0, prediction)
    hour = int(timestamp[11:13])
    scale_input = [prediction, raw["PM25_current"], raw["PM25_std_24"], abs(raw["PM25_change_1"]) if raw["PM25_change_1"] is not None else None, float(hour)]
    interval = bundle["interval"]
    sigma = max(interval["floor"], math.expm1(evaluate_hgb(interval["scale_model"], scale_input)))
    width = interval["q"] * sigma
    return {"predicted": prediction, "lower": max(0.0, prediction - width), "upper": prediction + width}


def main():
    DESTINATION.mkdir(parents=True, exist_ok=True)
    for horizon in HORIZONS:
        bundle = export_selected(horizon)
        output = DESTINATION / f"{horizon}.json"
        output.write_text(json.dumps(bundle, separators=(",", ":"), allow_nan=False), encoding="utf-8")
        print(horizon, output.stat().st_size, "bytes")


if __name__ == "__main__":
    main()

"""Package the selected models and held-out feature rows for on-demand inference."""

import csv
import json
import shutil
import sqlite3
import zlib
from pathlib import Path

from api.server import EVALUATION, HORIZONS


ROOT = Path(__file__).resolve().parents[1]
SERVICE = ROOT / "inference_service"
ARTIFACTS = SERVICE / "artifacts"
EXCLUDED = {
    "target", "target_time", "seasonal_persistence", "prediction",
    "lower", "upper", "covered", "regime", "month",
}


def encode_features(row, columns):
    features = []
    for key in columns:
        value = row[key]
        if key in ("Location", "datetime"):
            features.append(value)
        else:
            features.append(float(value) if value else None)
    return zlib.compress(json.dumps(features, separators=(",", ":")).encode(), 6)


def main():
    (ARTIFACTS / "training").mkdir(parents=True, exist_ok=True)
    (ARTIFACTS / "evaluation").mkdir(parents=True, exist_ok=True)
    for name in ("inference.py", "feature_engineering.py", "feature_schema.json"):
        shutil.copyfile(EVALUATION / name, ARTIFACTS / name)
    shutil.copyfile(
        EVALUATION / "training/model_metadata.json",
        ARTIFACTS / "training/model_metadata.json",
    )
    for horizon in HORIZONS:
        shutil.copyfile(
            EVALUATION / f"training/selected_{horizon}h.joblib",
            ARTIFACTS / f"training/selected_{horizon}h.joblib",
        )
        shutil.copyfile(
            EVALUATION / f"evaluation/adaptive_interval_{horizon}h.joblib",
            ARTIFACTS / f"evaluation/adaptive_interval_{horizon}h.joblib",
        )

    database = SERVICE / "data/test_rows.sqlite"
    database.parent.mkdir(parents=True, exist_ok=True)
    if database.exists():
        database.unlink()
    with sqlite3.connect(database) as connection:
        connection.execute("CREATE TABLE feature_columns (position INTEGER PRIMARY KEY, name TEXT NOT NULL)")
        connection.execute("""
            CREATE TABLE test_rows (
                station TEXT NOT NULL,
                horizon INTEGER NOT NULL,
                observed_at TEXT NOT NULL,
                target_at TEXT NOT NULL,
                actual REAL NOT NULL,
                saved_prediction REAL NOT NULL,
                features BLOB NOT NULL,
                PRIMARY KEY (station, horizon, observed_at)
            )
        """)
        feature_columns = None
        for horizon in HORIZONS:
            path = EVALUATION / f"evaluation/selected_predictions_intervals_{horizon}h.csv"
            with path.open(newline="") as file:
                rows = csv.DictReader(file)
                columns = [name for name in rows.fieldnames if name not in EXCLUDED]
                if feature_columns is None:
                    feature_columns = columns
                    connection.executemany(
                        "INSERT INTO feature_columns VALUES (?, ?)", enumerate(columns)
                    )
                elif columns != feature_columns:
                    raise ValueError("Feature columns differ across forecast horizons.")
                connection.executemany(
                    "INSERT INTO test_rows VALUES (?, ?, ?, ?, ?, ?, ?)",
                    (
                        (
                            row["Location"], horizon, row["datetime"], row["target_time"],
                            float(row["target"]), float(row["prediction"]), encode_features(row, columns),
                        )
                        for row in rows
                    ),
                )
        count = connection.execute("SELECT count(*) FROM test_rows").fetchone()[0]
    print(f"Packaged {count} held-out rows in {database}")


if __name__ == "__main__":
    main()

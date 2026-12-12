"""On-demand PM2.5 inference for the built-in CAMS-BD test dataset."""

from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
import json
import os
import sqlite3
import sys
import time
import zlib


ROOT = Path(__file__).resolve().parent
ARTIFACTS = ROOT / "artifacts"
DATABASE = ROOT / "data/test_rows.sqlite"
sys.path.insert(0, str(ARTIFACTS))


def predict(dataset, station, horizon, observed_at):
    from inference import forecast_features
    if dataset != "cams_bd_test":
        raise ValueError("Choose the CAMS-BD held-out test dataset.")
    if horizon not in (1, 6, 24):
        raise ValueError("Choose a 1, 6, or 24 hour horizon.")
    with sqlite3.connect(DATABASE) as connection:
        row = connection.execute(
            "SELECT target_at, actual, saved_prediction, features FROM test_rows "
            "WHERE station = ? AND horizon = ? AND observed_at = ?",
            (station, horizon, observed_at),
        ).fetchone()
        columns = [item[0] for item in connection.execute(
            "SELECT name FROM feature_columns ORDER BY position"
        )]
    if row is None:
        raise LookupError("This test row was not found.")
    target_at, actual, saved_prediction, compressed = row
    values = json.loads(zlib.decompress(compressed))
    features = {key: (float("nan") if value is None else value) for key, value in zip(columns, values)}
    start = time.monotonic()
    result = forecast_features(ARTIFACTS, features, horizon)
    elapsed = round((time.monotonic() - start) * 1000)
    prediction = result["pm25"]
    metadata = json.loads((ARTIFACTS / "training/model_metadata.json").read_text())
    return {
        "source": "on_demand_model_inference",
        "dataset": dataset,
        "station": station,
        "horizon_hours": horizon,
        "observed_at": observed_at,
        "target_at": target_at,
        "actual": actual,
        "predicted": prediction,
        "lower": result["lower"],
        "upper": result["upper"],
        "absolute_error": abs(prediction - actual),
        "inside_interval": result["lower"] <= actual <= result["upper"],
        "saved_prediction": saved_prediction,
        "model": metadata["winners"][str(horizon)],
        "inference_ms": elapsed,
        "unit": "µg/m³",
    }


class Handler(BaseHTTPRequestHandler):
    def send_json(self, status, payload):
        data = json.dumps(payload, allow_nan=False).encode()
        self.send_response(status)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Cache-Control", "no-store")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def do_GET(self):
        if self.path == "/api/v1/health":
            return self.send_json(200, {"status": "ok", "model_ready": DATABASE.exists()})
        if self.path == "/api/v1/datasets":
            return self.send_json(200, {"datasets": [{
                "id": "cams_bd_test", "name": "CAMS-BD held-out test", "horizons": [1, 6, 24]
            }]})
        return self.send_json(404, {"error": "Endpoint not found"})

    def do_POST(self):
        if self.path != "/api/v1/predict":
            return self.send_json(404, {"error": "Endpoint not found"})
        try:
            size = int(self.headers.get("Content-Length", "0"))
            if size < 1 or size > 4096:
                raise ValueError("Invalid request size.")
            body = json.loads(self.rfile.read(size))
            station = body["station"]
            observed_at = body["observed_at"]
            horizon = body["horizon_hours"]
            dataset = body.get("dataset", "cams_bd_test")
            if not isinstance(station, str) or not isinstance(observed_at, str) or not isinstance(horizon, int):
                raise ValueError("Provide a station, row timestamp, and horizon.")
            return self.send_json(200, predict(dataset, station, horizon, observed_at))
        except (ValueError, KeyError, TypeError, json.JSONDecodeError) as error:
            return self.send_json(400, {"error": str(error)})
        except LookupError as error:
            return self.send_json(404, {"error": str(error)})
        except Exception:
            self.log_exception()
            return self.send_json(500, {"error": "Model inference failed."})

    def log_exception(self):
        import traceback
        traceback.print_exc()


if __name__ == "__main__":
    port = int(os.environ.get("PORT", "8000"))
    server = ThreadingHTTPServer(("0.0.0.0", port), Handler)
    print(f"Inference API listening on {port}", flush=True)
    server.serve_forever()

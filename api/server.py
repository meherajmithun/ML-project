"""Small, dependency-free API for the saved PM2.5 evaluation results."""

from collections import defaultdict
from csv import DictReader
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.parse import parse_qs, urlparse
import argparse
import json


ROOT = Path(__file__).resolve().parents[1]
EVALUATION = ROOT / "03_evaluation"
HORIZONS = (1, 6, 24)


def load_results():
    models = {}
    with (EVALUATION / "training/test_results.csv").open(newline="") as file:
        for row in DictReader(file):
            if row["selected"] == "True":
                models[int(row["horizon"])] = {
                    "name": row["model"],
                    "mae": float(row["MAE"]),
                    "rmse": float(row["RMSE"]),
                    "r2": float(row["R2"]),
                }

    interval_metrics = {}
    with (EVALUATION / "evaluation/adaptive_interval_metrics.csv").open(newline="") as file:
        for row in DictReader(file):
            if row["method"] == "adaptive_normalized":
                interval_metrics[int(row["horizon"])] = {
                    "nominal_coverage": float(row["nominal"]),
                    "observed_coverage": float(row["coverage"]),
                }

    series = defaultdict(list)
    for horizon in HORIZONS:
        path = EVALUATION / f"evaluation/selected_predictions_intervals_{horizon}h.csv"
        with path.open(newline="") as file:
            for row in DictReader(file):
                series[(row["Location"], horizon)].append({
                    "observed_at": row["datetime"],
                    "target_at": row["target_time"],
                    "current": float(row["PM25_current"]),
                    "actual": float(row["target"]),
                    "predicted": float(row["prediction"]),
                    "lower": float(row["lower"]),
                    "upper": float(row["upper"]),
                })
    for rows in series.values():
        rows.sort(key=lambda row: row["observed_at"])
    return models, interval_metrics, series


class Handler(BaseHTTPRequestHandler):
    models = {}
    interval_metrics = {}
    series = {}

    def send_json(self, status, payload):
        data = json.dumps(payload, allow_nan=False).encode()
        self.send_response(status)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Cache-Control", "no-store")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def do_GET(self):
        url = urlparse(self.path)
        if url.path == "/api/v1/health":
            return self.send_json(200, {"status": "ok", "source": "saved_test_evaluation"})
        if url.path == "/api/v1/stations":
            stations = sorted({station for station, _ in self.series})
            return self.send_json(200, {"stations": stations, "horizons": HORIZONS})
        if url.path != "/api/v1/dashboard":
            return self.send_json(404, {"error": "Endpoint not found"})

        query = parse_qs(url.query)
        station = query.get("station", ["BARC"])[0]
        try:
            horizon = int(query.get("horizon", ["1"])[0])
        except ValueError:
            return self.send_json(400, {"error": "horizon must be 1, 6, or 24"})
        if horizon not in HORIZONS:
            return self.send_json(400, {"error": "horizon must be 1, 6, or 24"})
        rows = self.series.get((station, horizon))
        if not rows:
            return self.send_json(404, {"error": "No evaluation results for this station"})
        latest = rows[-1]
        return self.send_json(200, {
            "source": "saved_test_evaluation",
            "station": station,
            "horizon_hours": horizon,
            "unit": "µg/m³",
            "latest": latest,
            "series": rows[-36:],
            "model": self.models[horizon],
            "interval": self.interval_metrics[horizon],
            "note": "Historical test results, not a live air-quality reading or live forecast.",
        })


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--host", default="127.0.0.1")
    parser.add_argument("--port", type=int, default=8000)
    args = parser.parse_args()
    Handler.models, Handler.interval_metrics, Handler.series = load_results()
    server = ThreadingHTTPServer((args.host, args.port), Handler)
    print(f"PM2.5 API at http://{args.host}:{args.port}/api/v1/health", flush=True)
    server.serve_forever()


if __name__ == "__main__":
    main()

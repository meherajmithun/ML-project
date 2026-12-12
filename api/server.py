"""Small, dependency-free API for the saved PM2.5 evaluation results."""

from collections import defaultdict
from csv import DictReader
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.parse import parse_qs, unquote, urlparse
import argparse
import json
import math


ROOT = Path(__file__).resolve().parents[1]
EVALUATION = ROOT / "03_evaluation"
HORIZONS = (1, 6, 24)
PAGE_SIZE = 100
INPUT_COLUMNS = {
    "PM2.5 now": "PM25_current",
    "PM10": "PM10",
    "Temperature": "Temp",
    "Humidity": "RH",
    "Wind speed": "WS",
    "SO₂": "SO2",
    "NO₂": "NO2",
    "CO": "CO",
    "O₃": "O3",
    "Pressure": "BP",
}
FEATURE_COLUMNS = [
    name for name in json.loads((EVALUATION / "feature_schema.json").read_text())["features"]
    if name != "Location"
]


def optional_number(value):
    if not value:
        return None
    number = float(value)
    return number if math.isfinite(number) else None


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
                    "inputs": {
                        label: optional_number(row[column])
                        for label, column in INPUT_COLUMNS.items()
                    },
                    "feature_values": [optional_number(row[column]) for column in FEATURE_COLUMNS],
                })
    for rows in series.values():
        rows.sort(key=lambda row: row["observed_at"])
    return models, interval_metrics, series


def dashboard_payload(station, horizon, models, interval_metrics, series):
    rows = series.get((station, horizon))
    if not rows:
        return None
    summary = lambda row: {key: value for key, value in row.items() if key != "feature_values"}
    return {
        "source": "saved_test_evaluation",
        "station": station,
        "horizon_hours": horizon,
        "unit": "µg/m³",
        "latest": summary(rows[-1]),
        "series": [summary(row) for row in rows[-36:]],
        "test_row_count": len(rows),
        "page_size": PAGE_SIZE,
        "page_count": math.ceil(len(rows) / PAGE_SIZE),
        "model": models[horizon],
        "interval": interval_metrics[horizon],
        "note": "Historical test results, not a live air-quality reading or live forecast.",
    }


def rows_payload(station, horizon, page, series):
    rows = series.get((station, horizon))
    if rows is None or page < 1:
        return None
    total_pages = math.ceil(len(rows) / PAGE_SIZE)
    if page > total_pages:
        return None
    start = (page - 1) * PAGE_SIZE
    newest_first = rows[::-1]
    return {
        "source": "saved_test_evaluation",
        "station": station,
        "horizon_hours": horizon,
        "page": page,
        "page_size": PAGE_SIZE,
        "page_count": total_pages,
        "total": len(rows),
        "rows": newest_first[start : start + PAGE_SIZE],
    }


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
        if url.path in ("/api/v1/stations", "/api/v1/stations.json"):
            stations = sorted({station for station, _ in self.series})
            return self.send_json(200, {"stations": stations, "horizons": HORIZONS})
        if url.path.startswith("/api/v1/rows/") and url.path.endswith(".json"):
            parts = url.path.removeprefix("/api/v1/rows/").removesuffix(".json").split("/")
            if len(parts) != 3:
                return self.send_json(404, {"error": "Endpoint not found"})
            station = unquote(parts[0])
            try:
                horizon, page = int(parts[1]), int(parts[2])
            except ValueError:
                return self.send_json(400, {"error": "horizon and page must be numbers"})
            if horizon not in HORIZONS:
                return self.send_json(400, {"error": "horizon must be 1, 6, or 24"})
            payload = rows_payload(station, horizon, page, self.series)
            if payload is None:
                return self.send_json(404, {"error": "No test rows for this station, horizon, and page"})
            return self.send_json(200, payload)
        if url.path.startswith("/api/v1/dashboard/") and url.path.endswith(".json"):
            parts = url.path.removeprefix("/api/v1/dashboard/").removesuffix(".json").split("/")
            if len(parts) != 2:
                return self.send_json(404, {"error": "Endpoint not found"})
            station = unquote(parts[0])
            horizon_text = parts[1]
        elif url.path == "/api/v1/dashboard":
            query = parse_qs(url.query)
            station = query.get("station", ["BARC"])[0]
            horizon_text = query.get("horizon", ["1"])[0]
        else:
            return self.send_json(404, {"error": "Endpoint not found"})
        try:
            horizon = int(horizon_text)
        except ValueError:
            return self.send_json(400, {"error": "horizon must be 1, 6, or 24"})
        if horizon not in HORIZONS:
            return self.send_json(400, {"error": "horizon must be 1, 6, or 24"})
        payload = dashboard_payload(station, horizon, self.models, self.interval_metrics, self.series)
        if payload is None:
            return self.send_json(404, {"error": "No evaluation results for this station"})
        return self.send_json(200, payload)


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

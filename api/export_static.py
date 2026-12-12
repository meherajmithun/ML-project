"""Export saved dashboard responses as small public JSON files."""

import json
from pathlib import Path

from api.server import HORIZONS, dashboard_payload, load_results


def main():
    models, interval_metrics, series = load_results()
    root = Path(__file__).resolve().parents[1] / "public_api/api/v1"
    root.mkdir(parents=True, exist_ok=True)
    stations = sorted({station for station, _ in series})
    (root / "stations.json").write_text(
        json.dumps({"stations": stations, "horizons": HORIZONS}, ensure_ascii=False),
        encoding="utf-8",
    )
    for station in stations:
        folder = root / "dashboard" / station
        folder.mkdir(parents=True, exist_ok=True)
        for horizon in HORIZONS:
            payload = dashboard_payload(station, horizon, models, interval_metrics, series)
            if payload is not None:
                (folder / f"{horizon}.json").write_text(
                    json.dumps(payload, ensure_ascii=False, allow_nan=False), encoding="utf-8"
                )
    print(f"Exported {len(stations)} stations and {len(series)} dashboard responses to {root}")


if __name__ == "__main__":
    main()

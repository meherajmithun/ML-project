"""Export saved dashboard responses as small public JSON files."""

import json
import shutil
from pathlib import Path

from api.server import HORIZONS, dashboard_payload, load_results, rows_payload


def main():
    models, interval_metrics, series = load_results()
    root = Path(__file__).resolve().parents[1] / "public_api/api/v1"
    root.mkdir(parents=True, exist_ok=True)
    stations = sorted({station for station, _ in series})
    (root / "stations.json").write_text(
        json.dumps({"stations": stations, "horizons": HORIZONS}, ensure_ascii=False),
        encoding="utf-8",
    )
    rows_root = root / "rows"
    if rows_root.exists():
        shutil.rmtree(rows_root)
    for station in stations:
        folder = root / "dashboard" / station
        folder.mkdir(parents=True, exist_ok=True)
        for horizon in HORIZONS:
            payload = dashboard_payload(station, horizon, models, interval_metrics, series)
            if payload is not None:
                (folder / f"{horizon}.json").write_text(
                    json.dumps(payload, ensure_ascii=False, allow_nan=False), encoding="utf-8"
                )
                pages = rows_root / station / str(horizon)
                pages.mkdir(parents=True, exist_ok=True)
                for page in range(1, payload["page_count"] + 1):
                    page_payload = rows_payload(station, horizon, page, series)
                    (pages / f"{page}.json").write_text(
                        json.dumps(page_payload, ensure_ascii=False, allow_nan=False),
                        encoding="utf-8",
                    )
    print(f"Exported {len(stations)} stations and {len(series)} dashboard responses to {root}")


if __name__ == "__main__":
    main()

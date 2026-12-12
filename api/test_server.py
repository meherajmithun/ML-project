import json
import threading
import unittest
from http.server import ThreadingHTTPServer
from pathlib import Path
from urllib.error import HTTPError
from urllib.request import urlopen

from api.server import Handler, load_results


class DashboardApiTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        Handler.models, Handler.interval_metrics, Handler.series = load_results()
        cls.server = ThreadingHTTPServer(("127.0.0.1", 0), Handler)
        cls.thread = threading.Thread(target=cls.server.serve_forever, daemon=True)
        cls.thread.start()
        cls.base = f"http://127.0.0.1:{cls.server.server_port}"

    @classmethod
    def tearDownClass(cls):
        cls.server.shutdown()
        cls.server.server_close()
        cls.thread.join()

    def get(self, path):
        with urlopen(self.base + path) as response:
            return json.load(response)

    def test_dashboard_returns_saved_model_results(self):
        stations = self.get("/api/v1/stations")
        self.assertIn("BARC", stations["stations"])
        self.assertEqual(stations["horizons"], [1, 6, 24])
        for horizon in stations["horizons"]:
            data = self.get(f"/api/v1/dashboard?station=BARC&horizon={horizon}")
            self.assertEqual(data["source"], "saved_test_evaluation")
            self.assertEqual(data["horizon_hours"], horizon)
            self.assertTrue(data["series"])
            self.assertLessEqual(data["latest"]["lower"], data["latest"]["predicted"])
            self.assertGreaterEqual(data["latest"]["upper"], data["latest"]["predicted"])
            self.assertGreater(data["model"]["rmse"], 0)

    def test_bad_horizon_is_rejected(self):
        with self.assertRaises(HTTPError) as caught:
            self.get("/api/v1/dashboard?station=BARC&horizon=5")
        self.assertEqual(caught.exception.code, 400)
        caught.exception.close()

    def test_static_export_matches_api(self):
        root = Path(__file__).resolve().parents[1] / "public_api/api/v1"
        with (root / "stations.json").open() as file:
            self.assertEqual(json.load(file), self.get("/api/v1/stations.json"))
        path = "/api/v1/dashboard/BARC/1.json"
        with (root / "dashboard/BARC/1.json").open() as file:
            self.assertEqual(json.load(file), self.get(path))
        page_path = "/api/v1/rows/BARC/1/1.json"
        with (root / "rows/BARC/1/1.json").open() as file:
            self.assertEqual(json.load(file), self.get(page_path))

    def test_all_held_out_rows_are_paged_without_duplicates(self):
        dashboard = self.get("/api/v1/dashboard/BARC/1.json")
        rows = []
        for page in range(1, dashboard["page_count"] + 1):
            payload = self.get(f"/api/v1/rows/BARC/1/{page}.json")
            self.assertEqual(payload["page"], page)
            self.assertLessEqual(len(payload["rows"]), 100)
            rows.extend(payload["rows"])
        self.assertEqual(len(rows), dashboard["test_row_count"])
        self.assertEqual(len({row["observed_at"] for row in rows}), len(rows))
        self.assertEqual(rows[0]["predicted"], dashboard["latest"]["predicted"])
        self.assertIsNotNone(rows[0]["inputs"]["PM2.5 now"])
        self.assertEqual(len(rows[0]["feature_values"]), 94)

    def test_static_pages_cover_every_test_row(self):
        root = Path(__file__).resolve().parents[1] / "public_api/api/v1"
        for (station, horizon), source_rows in Handler.series.items():
            with (root / "dashboard" / station / f"{horizon}.json").open() as file:
                dashboard = json.load(file)
            count = 0
            for page in range(1, dashboard["page_count"] + 1):
                with (root / "rows" / station / str(horizon) / f"{page}.json").open() as file:
                    payload = json.load(file)
                count += len(payload["rows"])
            self.assertEqual(count, len(source_rows), (station, horizon))


if __name__ == "__main__":
    unittest.main()

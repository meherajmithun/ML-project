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


if __name__ == "__main__":
    unittest.main()

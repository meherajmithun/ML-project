import json
import sqlite3
import sys
import threading
import types
import unittest
from http.server import ThreadingHTTPServer
from unittest.mock import patch
from urllib.request import Request, urlopen

from inference_service.app import DATABASE, Handler, predict


class InferenceApiTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        with sqlite3.connect(DATABASE) as connection:
            cls.station, cls.horizon, cls.observed_at, cls.actual = connection.execute(
                "SELECT station, horizon, observed_at, actual FROM test_rows LIMIT 1"
            ).fetchone()
        cls.server = ThreadingHTTPServer(("127.0.0.1", 0), Handler)
        cls.thread = threading.Thread(target=cls.server.serve_forever, daemon=True)
        cls.thread.start()

    @classmethod
    def tearDownClass(cls):
        cls.server.shutdown()
        cls.server.server_close()
        cls.thread.join()

    def fake_model(self):
        module = types.ModuleType("inference")

        def forecast(root, features, horizon):
            self.assertEqual(features["Location"], self.station)
            self.assertEqual(features["datetime"], self.observed_at)
            self.assertGreater(len(features), 90)
            return {"pm25": 50.0, "lower": 40.0, "upper": 60.0}

        module.forecast_features = forecast
        return module

    def test_selected_row_runs_through_model(self):
        with patch.dict(sys.modules, {"inference": self.fake_model()}):
            result = predict("cams_bd_test", self.station, self.horizon, self.observed_at)
        self.assertEqual(result["source"], "on_demand_model_inference")
        self.assertEqual(result["predicted"], 50.0)
        self.assertEqual(result["actual"], self.actual)
        self.assertEqual(result["absolute_error"], abs(50.0 - self.actual))

    def test_post_endpoint_returns_prediction(self):
        body = json.dumps({
            "dataset": "cams_bd_test", "station": self.station,
            "horizon_hours": self.horizon, "observed_at": self.observed_at,
        }).encode()
        request = Request(
            f"http://127.0.0.1:{self.server.server_port}/api/v1/predict",
            data=body,
            headers={"Content-Type": "application/json"},
        )
        with patch.dict(sys.modules, {"inference": self.fake_model()}):
            with urlopen(request) as response:
                result = json.load(response)
        self.assertEqual(result["predicted"], 50.0)


if __name__ == "__main__":
    unittest.main()

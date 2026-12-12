# PM2.5 — four notebook workflow
Run 01 → 02 → 03 → 04. Each notebook exports a cumulative ZIP containing all required artifacts for the next notebook. In Kaggle, download the ZIP and upload it as a private dataset (keep the ZIP intact), then attach that dataset to the next notebook. If Kaggle extracts it automatically, the next notebook attempts to locate the extracted artifacts; if detection fails, manually copy the extracted folder contents into `/kaggle/working/pm25_modular_v1`. On a local machine, keep the same working directory. Only Notebook 01 requires the original CSV. Install xgboost, catboost, shap and lime if missing; the other dependencies are standard Kaggle Python libraries.

The nominal chronological 70/15/15 split reserves 10% for model selection and 5% for calibration inside validation. Eligible row percentages differ because missing observations and boundary-crossing targets are removed. Five folds use fixed configurations within training only, with a default 8,000-row cap per CV training fit (smaller model-specific caps still apply). Full final training retains its original budgets. Model selection uses validation, never the test. The two 985 policies are both retained; exclusion is a sensitivity analysis, not proof of a sensor fault. The five-fold stage has 180 fits, so it can still take significant time; fold-level checkpoints save progress. Checkpoints are local and not a guarantee against loss of Kaggle runtime storage. Download results between stages. Historical feature inputs must be real observations, not invented.

Deployment artifacts in the final archive: feature_schema.json, feature_engineering.py, inference.py, training/model_metadata.json, training/selected_*h.joblib, evaluation/adaptive_interval_*h.joblib, explain_inference.py, explanation backgrounds, historical data and requirements.txt. Use `forecast_history(root, history, horizon)` or `forecast_features(root, prepared_row, horizon)` from inference.py. Ensure the artifact root is on Python's import path. The inference helper returns static adaptive intervals; rolling online intervals require future-observed residual management in the backend. Use `explain_inference.explain_features(root, prepared_row, horizon)` for optional SHAP contributions after Notebook 04 completes successfully.

Notebook source was adapted from the executed notebook6e45ac23e0.ipynb. Old outputs were intentionally removed. New split/evaluation results need execution on the raw CSV. The raw dataset is not included in this bundle.

## Mobile results dashboard

The mobile app reads public JSON responses in `public_api/` over HTTPS from this GitHub repository. It works on Wi-Fi or mobile data without a local server. The responses contain historical 2024 held-out test rows and evaluation metrics from `03_evaluation/`; they are not current air quality readings. After changing the evaluation files or model artifacts, regenerate and push the responses:

```bash
python3 -m api.export_static
python3 -m api.export_portable_models
git add public_api && git commit -m "Update dashboard results" && git push
```

The JSON routes are `/api/v1/stations.json`, `/api/v1/dashboard/<station>/<horizon>.json`, `/api/v1/rows/<station>/<horizon>/<page>.json`, and `/models/<horizon>.json`, where the horizon is `1`, `6`, or `24` and pages start at `1`. Each dashboard response contains a saved test sample, 36 recent samples, selected model test metrics, interval coverage, and the held-out test row count. The Test data tab loads 100 rows per page. Tapping a row opens its detail page. Pressing **Run model** fetches the trained model through HTTPS, runs it on the phone using the row's prepared features, then reveals the fresh prediction, prediction interval, and recorded actual value. No manual feature entry is needed. The actual value is historical, not a live sensor reading.

Build the Flutter Android app from `mobile/`:

```bash
flutter pub get
flutter build apk --release
```

The APK is at `mobile/build/app/outputs/flutter-apk/app-release.apk`. For local API development, start `python3 -m api.server --host 0.0.0.0 --port 8000` and build with `--dart-define=API_BASE_URL=http://10.0.2.2:8000` for an Android emulator. For a physical device on the same network, use the computer's LAN IP instead. The local API also retains `GET /api/v1/health` and the original query route.

Check the implementation with `python3 -m unittest api.test_server -v`, `cd mobile && flutter analyze`, and `cd mobile && flutter test`.

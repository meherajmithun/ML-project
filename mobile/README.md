# Air Study Android app

This Flutter dashboard fetches held-out PM2.5 test rows and trained model data over HTTPS from the repository's `public_api/` directory. It works on Wi-Fi or mobile data. No computer or local API server is needed after installation. Select the CAMS-BD test dataset, monitoring station, and forecast horizon. The Test data tab pages through the full held-out test split, 100 rows at a time. Tap a row to run the selected model on the phone and compare its new prediction and interval with the recorded actual value. The detail page also shows selected input measurements and has a **Run model again** button.

From this directory, run `flutter pub get` and `flutter build apk --release`. Install `build/app/outputs/flutter-apk/app-release.apk` on an Android phone.

The test dataset contains historical 2024 measurements and actual targets, not live sensor readings or a current forecast. The default response URL is in `lib/main.dart`; `--dart-define=API_BASE_URL=...` can point to a local API for development. An optional hosted Python inference service can be built with `python3 -m api.build_inference_bundle` and deployed from `inference_service/`; then set `--dart-define=MODEL_API_BASE_URL=https://your-service` to use it instead of inference on the phone.

The Android launcher artwork is generated from `tool/generate_app_icon.swift`. Run `tool/regenerate_android_icons.sh` on a Mac to rebuild all launcher density assets.

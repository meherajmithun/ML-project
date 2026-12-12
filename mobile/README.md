# Air Study Android app

This Flutter dashboard fetches saved PM2.5 test results over HTTPS from the public JSON responses in the repository's `public_api/` directory. It works on Wi-Fi or mobile data. No computer or local API server is needed after installation. The Test data tab pages through the full held-out test split, 100 rows at a time. Tap a row to compare its saved prediction with the actual value and inspect selected input measurements.

From this directory, run `flutter pub get` and `flutter build apk --release`. Install `build/app/outputs/flutter-apk/app-release.apk` on an Android phone.

The app displays historical 2024 model evaluation results, not live sensor readings or a current forecast. The default response URL is in `lib/main.dart`; `--dart-define=API_BASE_URL=...` can point to a local API for development.

The Android launcher artwork is generated from `tool/generate_app_icon.swift`. Run `tool/regenerate_android_icons.sh` on a Mac to rebuild all launcher density assets.

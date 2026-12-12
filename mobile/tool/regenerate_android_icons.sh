#!/usr/bin/env bash
set -euo pipefail

mobile_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
swift "$mobile_dir/tool/generate_app_icon.swift" "$mobile_dir/assets/app_icon.png"

for entry in mdpi:48 hdpi:72 xhdpi:96 xxhdpi:144 xxxhdpi:192; do
  density="${entry%%:*}"
  size="${entry##*:}"
  sips -z "$size" "$size" "$mobile_dir/assets/app_icon.png" \
    --out "$mobile_dir/android/app/src/main/res/mipmap-$density/ic_launcher.png" >/dev/null
done

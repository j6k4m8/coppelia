#!/usr/bin/env bash
# The offline integration tests need a runner to control screen and network state.
set -euo pipefail
device=emulator-5554
adb_device() { adb -s "$device" "$@"; }
test_android() { flutter test --no-pub -d "$device" --reporter expanded "$@"; }

test_android integration_test/app_test.dart

# The emulator has mobile data. Only the Wi-Fi-only transfer should wait.
adb_device shell svc wifi disable
trap 'adb_device shell input keyevent KEYCODE_WAKEUP; adb_device shell svc wifi enable' EXIT
test_android integration_test/offline_download_test.dart --dart-define=DOWNLOAD_TEST_WIFI=true |
  while IFS= read -r line; do
    echo "$line"
    case "$line" in
      *BACKGROUND_BATCH_READY*)
        adb_device shell input keyevent KEYCODE_SLEEP </dev/null
        ;;
      *WIFI_RECONNECT_READY*)
        adb_device shell input keyevent KEYCODE_WAKEUP </dev/null
        adb_device shell svc wifi enable </dev/null
        ;;
    esac
  done

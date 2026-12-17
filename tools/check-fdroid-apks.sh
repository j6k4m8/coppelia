#!/usr/bin/env bash
# Check the signed release assets against the com.matelsky.coppelia fdroiddata recipe.
set -euo pipefail

build_tools=$(find "${ANDROID_HOME:?}/build-tools" -mindepth 1 -maxdepth 1 -type d | sort -V | tail -1)
signer=d9ce878c3e5b5e33a75e2d8f669652a319adacc346d3777c37302c3133c467e4
version=$(awk '/^version:/ {print $2}' pubspec.yaml)
abis=(armeabi-v7a arm64-v8a x86_64)
for i in "${!abis[@]}"; do
  apk="Coppelia-android-${abis[i]}.apk"
  code=$(( ${version#*+} * 10 + i + 1 ))
  info=$("$build_tools/aapt" dump badging "$apk")
  grep -F "package: name='com.matelsky.coppelia' versionCode='$code' versionName='${version%+*}'" <<<"$info"
  grep -Fx "native-code: '${abis[i]}'" <<<"$info"
  cert=$("$build_tools/apksigner" verify --print-certs "$apk")
  # Build Tools 37 changed the prefix from "Signer #1" to "V2 Signer".
  digests=$(sed -n 's/^.*certificate SHA-256 digest: //p' <<<"$cert" | sort -u)
  if [[ "$digests" != "$signer" ]]; then
    echo "Unexpected signing certificate for $apk (SHA-256 $digests)" >&2
    exit 1
  fi
  manifest=$("$build_tools/aapt" dump xmltree "$apk" AndroidManifest.xml)
  if grep -Fq 'com.google.android.gms.cast' <<<"$manifest"; then
    echo "Google Cast SDK found in $apk" >&2
    exit 1
  fi
done

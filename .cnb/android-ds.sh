#!/usr/bin/env bash
# Produce the dual-screen release candidate only. Signing is a separate step.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
[[ ${CNB_REPO_SLUG_LOWERCASE:-} == palmmuse/openpal4ds && ${CNB_BRANCH:-} == dev &&
   ${CNB_EVENT:-} == web_trigger_android_ds && ${CNB_COMMIT:-} =~ ^[[:xdigit:]]{40}$ ]] || {
  echo 'Only the manual PalmMuse/OpenPAL4DS dev release is allowed' >&2
  exit 1
}
: "${PAL4_ANDROID_DEPS:?Missing the CNB Android dependency image}"
: "${ANDROID_HOME:?Missing Android SDK}"
version=$(<launcher/versions/android.txt)
code=$(<launcher/versions/android-ds-code.txt)
[[ $version =~ ^[0-9]+\.[0-9]+\.[0-9]+$ && $code =~ ^[1-9][0-9]*$ ]]
python3 -B -m unittest discover -s tools/ci -p test_cnb_release.py
python3 -B -m unittest discover -s launcher/ports/android/tests -p test_update_manifest.py
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir "$work/assets"
c++ -std=c++20 -I. launcher/tests/update_manifest_tests.cpp launcher/core/update/update_manifest.cpp -o "$work/check-manifest"
"$work/check-manifest"
c++ -std=c++20 game/ports/android-ds/tests/battle_selector_tests.cpp -o "$work/check-battle"
"$work/check-battle"

deps="$PAL4_ANDROID_DEPS"
"$deps/gradle-8.9/bin/gradle" --no-daemon --max-workers=8 --build-cache --console=plain \
  -p game/ports/android-ds :app:testDebugUnitTest :app:assemblePublicRelease \
  -Ppal4OutputRoot="$work/build" -Ppal4Assets="$work/assets" -Ppal4Abis=arm64-v8a \
  -Ppal4NativeWorkers=8 -Ppal4Sdl2Root="$deps/SDL2-2.32.10" \
  -Ppal4SdlMixerRoot="$deps/SDL2_mixer-2.8.1" -Ppal4FfmpegRoot="$deps/ffmpeg" \
  -Ppal4GitCommit="$CNB_COMMIT" -Ppal4AppLabel="仙剑四 · 双屏" \
  -Ppal4DsOnlineUpdates=true -Ppal4OnlineUpdates=false

app="$work/build/android-ds/app"
config="$app/generated/source/buildConfig/publicRelease/org/pal4/port/BuildConfig.java"
grep -Fq 'boolean ONLINE_UPDATES = true;' "$config"
grep -Fq 'String UPDATE_CHANNEL = "android-ds";' "$config"
apk="$app/outputs/apk/publicRelease/app-publicRelease-unsigned.apk"
unzip -tq "$apk"
aapt="$ANDROID_HOME/build-tools/35.0.0/aapt"
python3 tools/ci/verify_apks.py --aapt "$aapt" --only android-ds "$apk"
# Exercise the OTA checks without publishing a manifest for an unsigned APK.
name="OpenPAL4-Android-DS-$version-c$code"
cp "$apk" "$work/$name.apk"
python3 launcher/ports/android/write_update_manifest.py --android-ds --aapt "$aapt" \
  --apk "$work/$name.apk" --output "$work/check-only.json"

mkdir -p build/cnb-apk
cp "$apk" build/cnb-apk/unsigned.apk

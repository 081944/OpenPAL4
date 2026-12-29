#!/usr/bin/env bash
set -euo pipefail
usage() { echo "usage: bash tools/ci/android.sh OUTPUT_DIR [android|android-ds]" >&2; exit 2; }
[[ $# == 1 || $# == 2 ]] || usage
port=${2-android}
case "$port" in
  android)    app_id=org.pal4.port.ci;      name=OpenPAL4-Android-arm64-unsigned.apk;    subdir= ;;
  android-ds) app_id=org.pal4.port.dual.ci; name=OpenPAL4-Android-DS-arm64-unsigned.apk; subdir=/android-ds ;;
  *) usage ;;
esac
: "${ANDROID_HOME:?Use an Android SDK with cmdline-tools and accepted licenses}"
repo=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)
work=$(mktemp -d "${RUNNER_TEMP:-/tmp}/openpal4-android.XXXXXXXX")
mkdir -p "$work/assets" "$1"
export JAVA_HOME="${JAVA_HOME_17_X64:-${JAVA_HOME:-}}"
export PATH="$JAVA_HOME/bin:$PATH"
"$JAVA_HOME/bin/java" -version 2>&1 | grep -Eq 'version "17[.]' || { echo 'JDK 17 is required' >&2; exit 1; }
bash "$repo/tools/ci/prepare-android.sh" "$work"
# Shared runner IPs can exhaust Central's request quota while resolving AGP.
# Prefer Google's Central mirror here only; retain the project's normal
# repositories for Google Maven, plugin markers and artifacts not yet mirrored.
cat > "$work/ci.init.gradle" <<'GRADLE'
beforeSettings { settings ->
    def mirrorUrl = 'https://maven-central.storage-download.googleapis.com/maven2/'
    settings.pluginManagement.repositories.maven { url = mirrorUrl }
    settings.dependencyResolutionManagement.repositories.maven { url = mirrorUrl }
}
GRADLE
# Development artifacts are not the official OTA channel and never use its signing key.
"$work/gradle-8.9/bin/gradle" --no-daemon --max-workers=2 -I "$work/ci.init.gradle" -p "$repo/game/ports/$port" :app:assemblePublicRelease \
  -Ppal4OutputRoot="$work/build" -Ppal4Assets="$work/assets" -Ppal4Abis=arm64-v8a \
  -Ppal4OnlineUpdates=false -Ppal4NativeWorkers=2 -Ppal4Sdl2Root="$work/SDL2-2.32.10" \
  -Ppal4SdlMixerRoot="$work/SDL2_mixer-2.8.1" -Ppal4FfmpegRoot="$work/ffmpeg" \
  -Ppal4DsOnlineUpdates=false \
  -Ppal4ApplicationId="$app_id" -Ppal4VersionName="0.0.0-ci.${GITHUB_RUN_NUMBER:-1}" -Ppal4VersionCode="${GITHUB_RUN_NUMBER:-1}"
config="$work/build$subdir/app/generated/source/buildConfig/publicRelease/org/pal4/port/BuildConfig.java"
grep -Fq 'boolean ONLINE_UPDATES = false;' "$config"
apk="$work/build$subdir/app/outputs/apk/publicRelease/app-publicRelease-unsigned.apk"
unzip -tq "$apk"
for lib in pal4_launcher pal4_android; do unzip -Z1 "$apk" "lib/arm64-v8a/lib$lib.so"; done
python3 "$repo/tools/ci/verify_apks.py" --ci --aapt "$ANDROID_HOME/build-tools/35.0.0/aapt" --only "$port" "$apk"
cp "$apk" "$1/$name"
(cd "$1" && sha256sum "$name" > SHA256SUMS.txt)

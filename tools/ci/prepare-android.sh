#!/usr/bin/env bash
# Shared by the stock GitHub runner and the cached CNB build image.
set -euo pipefail
repo=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)
work=${1:?Expected a fresh absolute dependency directory}
mkdir -p "$work"
"$ANDROID_HOME/cmdline-tools/latest/bin/sdkmanager" 'platforms;android-35' 'build-tools;35.0.0' 'ndk;27.2.12479018' 'cmake;3.31.6'
fetch() {
  curl --fail --location --retry 3 "$1" -o "$work/$2"
  printf '%s  %s\n' "$3" "$work/$2" | sha256sum --check -
}
fetch https://services.gradle.org/distributions/gradle-8.9-bin.zip gradle.zip d725d707bfabd4dfdc958c624003b3c80accc03f7037b5122c4b1d0ef15cecab
fetch https://github.com/libsdl-org/SDL/releases/download/release-2.32.10/SDL2-2.32.10.tar.gz sdl.tar.gz 5f5993c530f084535c65a6879e9b26ad441169b3e25d789d83287040a9ca5165
fetch https://github.com/libsdl-org/SDL_mixer/releases/download/release-2.8.1/SDL2_mixer-2.8.1.tar.gz mixer.tar.gz cb760211b056bfe44f4a1e180cc7cb201137e4d1572f2002cc1be728efd22660
fetch https://ffmpeg.org/releases/ffmpeg-7.1.1.tar.xz ffmpeg.tar.xz 733984395e0dbbe5c046abda2dc49a5544e7e0e1e2366bba849222ae9e3a03b1
unzip -q "$work/gradle.zip" -d "$work"
for archive in sdl.tar.gz mixer.tar.gz ffmpeg.tar.xz; do tar -xf "$work/$archive" -C "$work"; done
bash "$repo/game/ports/android/build-bink-ffmpeg.sh" "$work/ffmpeg-7.1.1" "$ANDROID_HOME/ndk/27.2.12479018" "$work/ffmpeg" arm64-v8a
rm -f "$work"/{gradle.zip,sdl.tar.gz,mixer.tar.gz,ffmpeg.tar.xz}

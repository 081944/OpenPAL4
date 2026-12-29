FROM eclipse-temurin:17-jdk-jammy

ENV ANDROID_HOME=/opt/android-sdk \
    ANDROID_SDK_ROOT=/opt/android-sdk \
    PAL4_ANDROID_DEPS=/opt/pal4-deps
RUN apt-get update && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
        build-essential ca-certificates curl file git ninja-build pkg-config python3 python-is-python3 unzip xz-utils \
    && rm -rf /var/lib/apt/lists/*

RUN curl -fsSL --retry 3 https://dl.google.com/android/repository/commandlinetools-linux-11076708_latest.zip -o /tmp/android.zip \
    && echo '2d2d50857e4eb553af5a6dc3ad507a17adf43d115264b1afc116f95c92e5e258  /tmp/android.zip' | sha256sum -c - \
    && mkdir -p "$ANDROID_HOME/cmdline-tools" \
    && unzip -q /tmp/android.zip -d "$ANDROID_HOME/cmdline-tools" \
    && mv "$ANDROID_HOME/cmdline-tools/cmdline-tools" "$ANDROID_HOME/cmdline-tools/latest" \
    && rm /tmp/android.zip \
    && (yes | "$ANDROID_HOME/cmdline-tools/latest/bin/sdkmanager" --licenses >/dev/null)

COPY tools/ci/prepare-android.sh /opt/pal4/tools/ci/
COPY game/ports/android/build-bink-ffmpeg.sh /opt/pal4/game/ports/android/
RUN bash /opt/pal4/tools/ci/prepare-android.sh "$PAL4_ANDROID_DEPS" \
    && rm -rf "$PAL4_ANDROID_DEPS/ffmpeg-7.1.1" "$PAL4_ANDROID_DEPS/ffmpeg/build-arm64-v8a"

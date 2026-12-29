#!/usr/bin/env bash
set -euo pipefail
: "${RUNNER_TEMP:?}"
app="$RUNNER_TEMP/pal4-hap"
out="$RUNNER_TEMP/package"
cp -R game/ports/harmonyos/ohos-app "$app"
mkdir -p "$app/entry/libs/arm64-v8a" "$out"
cp "$RUNNER_TEMP"/hap-libs/* "$app/entry/libs/arm64-v8a/"
# Native targets were built explicitly with a bounded Ninja job count. Avoid a second build.
(
    cd "$app"
    jq 'del(.buildOption.externalNativeOptions)' entry/build-profile.json5 > entry/profile.tmp
    mv entry/profile.tmp entry/build-profile.json5
    cp entry/src/main/module.json5.mobile.template entry/src/main/module.json5
    ohpm install --all --registry https://ohpm.openharmony.cn/ohpm/
    hvigorw --mode module -p product=default -p module=entry@default -p buildMode=release assembleHap --no-daemon
)
name=OpenPAL4-HarmonyOS-arm64-unsigned.hap
cp "$app/entry/build/default/outputs/default/entry-default-unsigned.hap" "$out/$name"
python3 game/ports/harmonyos/ci/verify_hap.py "$out/$name"
(cd "$out" && sha256sum "$name" > SHA256SUMS.txt)

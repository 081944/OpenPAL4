#!/usr/bin/env bash
# Only this stage imports the signing material from the CNB key repository.
set -euo pipefail
set +x
cd "$(dirname "${BASH_SOURCE[0]}")/.."
: "${PAL4_DS_KEYSTORE_B64:?Missing CNB signing key}"
: "${PAL4_DS_STORE_PASSWORD:?Missing CNB signing password}"
tools="${ANDROID_HOME:?}/build-tools/35.0.0"
out=build/cnb-apk
version=$(<launcher/versions/android.txt)
code=$(<launcher/versions/android-ds-code.txt)
[[ $version =~ ^[0-9]+\.[0-9]+\.[0-9]+$ && $code =~ ^[1-9][0-9]*$ ]]
apk="OpenPAL4-Android-DS-$version-c$code.apk"
temp=$(mktemp -d)
trap 'rm -rf "$temp"' EXIT
python3 -c 'import base64, os, sys; sys.stdout.buffer.write(base64.b64decode(os.environ["PAL4_DS_KEYSTORE_B64"], validate=True))' > "$temp/ds.p12"
unset PAL4_DS_KEYSTORE_B64
"$tools/zipalign" -f -P 16 4 "$out/unsigned.apk" "$temp/aligned.apk"
"$tools/apksigner" sign --ks "$temp/ds.p12" --ks-key-alias androiddebugkey \
  --ks-pass env:PAL4_DS_STORE_PASSWORD --key-pass env:PAL4_DS_STORE_PASSWORD \
  --v4-signing-enabled false --out "$temp/$apk" "$temp/aligned.apk"
unset PAL4_DS_STORE_PASSWORD
rm -f "$temp/ds.p12"
"$tools/apksigner" verify --verbose --print-certs "$temp/$apk" > "$temp/verified"
# Pin the signer of the deployed 0.1.39 c41 APK, not just the certificate name.
grep -Fxq 'Number of signers: 1' "$temp/verified"
grep -Fxq 'Verified using v2 scheme (APK Signature Scheme v2): true' "$temp/verified"
grep -Fxq 'Verified using v3 scheme (APK Signature Scheme v3): true' "$temp/verified"
grep -Fxq 'Signer #1 certificate SHA-256 digest: f94ff475073c983753cfa18706bec0b919486a8ad4a3b66398c0d636bfc7ae18' "$temp/verified" || {
  echo "Wrong signing certificate for existing dual-screen installs" >&2
  exit 1
}
"$tools/zipalign" -c -P 16 4 "$temp/$apk"
python3 tools/ci/verify_apks.py --aapt "$tools/aapt" --only android-ds "$temp/$apk"
python3 launcher/ports/android/write_update_manifest.py --android-ds --aapt "$tools/aapt" \
  --apk "$temp/$apk" --output "$out/latest.json"
cp "$temp/$apk" "$out/$apk"
(cd "$out" && sha256sum "$apk" latest.json | tee SHA256SUMS.txt)

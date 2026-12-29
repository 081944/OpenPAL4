"""Prepare a CNB key-repository entry on the original signing Mac. Never print it."""
import base64
import hashlib
import os
from pathlib import Path
import secrets
import subprocess
import tempfile


def signing_values():
    source = Path.home() / ".android/debug.keystore"
    if not source.is_file():
        raise SystemExit("Missing original Android keystore")
    alias = "androiddebugkey"
    homes = [os.getenv("JAVA_HOME"), "/opt/homebrew/opt/openjdk@17",
             "/Applications/Android Studio.app/Contents/jbr/Contents/Home", "/usr/local/opt/openjdk@17"]
    candidates = (Path(home) / "bin/keytool" for home in homes if home)
    keytool = next((path for path in candidates if path.is_file()), "keytool")
    cert = subprocess.check_output([keytool, "-exportcert", "-alias", alias, "-keystore", source,
                                    "-storepass", "android"])
    if hashlib.sha256(cert).hexdigest() != "f94ff475073c983753cfa18706bec0b919486a8ad4a3b66398c0d636bfc7ae18":
        raise SystemExit("This Mac does not have the original dual-screen certificate")
    # Rewrap only the existing key, using a new password. Leave the source unchanged.
    password = secrets.token_hex(32)
    with tempfile.TemporaryDirectory() as folder:
        target = Path(folder) / "ds.p12"
        subprocess.run([keytool, "-importkeystore", "-noprompt", "-srcalias", alias,
                        "-srckeystore", source, "-srcstorepass", "android", "-srckeypass", "android",
                        "-destkeystore", target, "-deststoretype", "PKCS12",
                        "-deststorepass:env", "DS_PASSWORD", "-destkeypass:env", "DS_PASSWORD"],
                       env=dict(os.environ, DS_PASSWORD=password), check=True)
        return {"PAL4_DS_KEYSTORE_B64": base64.b64encode(target.read_bytes()).decode("ascii"),
                "PAL4_DS_STORE_PASSWORD": password}


if __name__ == "__main__":
    values = signing_values()
    content = ("allow_slugs: [PalmMuse/OpenPAL4DS, palmmuse/openpal4ds]\n"
               "allow_branches: [dev]\n"
               "allow_events: [web_trigger_android_ds]\n")
    content += "".join(f'{key}: "{value}"\n' for key, value in values.items())
    subprocess.run(["pbcopy"], input=content.encode("ascii"), check=True)
    print("已复制到剪贴板。仅粘贴到 CNB 密钥仓库的 android-ds.yml，保存后清空剪贴板。")

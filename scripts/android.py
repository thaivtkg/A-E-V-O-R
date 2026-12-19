"""Build a locally signed APK. Keep the signing key outside the repo."""

import os, secrets, subprocess, shutil
from pathlib import Path
import win32crypt

root = Path(__file__).resolve().parents[1]
keys = Path(os.environ["LOCALAPPDATA"]) / "AevorSigning"
keys.mkdir(exist_ok=True)
key = keys / "release.p12"
secret = keys / "password.dpapi"
if not key.exists() and not secret.exists():
    secret.write_bytes(
        win32crypt.CryptProtectData(
            secrets.token_hex(32).encode(), "Aevor signing", None, None, None, 1
        )
    )
env = os.environ.copy()
env["AEVOR_PASSWORD"] = win32crypt.CryptUnprotectData(
    secret.read_bytes(), None, None, None, 1
)[1].decode()
env["AEVOR_KEY"] = str(key)
if not key.exists():
    subprocess.run(
        [
            "keytool",
            "-genkeypair",
            "-keystore",
            key,
            "-storetype",
            "PKCS12",
            "-storepass:env",
            "AEVOR_PASSWORD",
            "-alias",
            "aevor",
            "-keyalg",
            "RSA",
            "-keysize",
            "3072",
            "-validity",
            "10000",
            "-dname",
            "CN=Aevor Local",
        ],
        env=env,
        check=True,
    )
app = root / "apps/android"
subprocess.run(
    ["cmd", "/c", "flutter", "build", "apk", "--release", "--split-per-abi", "--no-pub"],
    cwd=app,
    env=env,
    check=True,
)
(root / "dist").mkdir(exist_ok=True)
for abi, name in (("arm64-v8a", "Aevor"), ("armeabi-v7a", "Aevor-armv7"), ("x86_64", "Aevor-x86_64")):
    shutil.copyfile(
        app / f"build/app/outputs/flutter-apk/app-{abi}-release.apk",
        root / f"dist/{name}.apk",
    )

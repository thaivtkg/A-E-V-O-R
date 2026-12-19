"""Archive source, portable Windows directory and SHA-256 manifest."""

import hashlib
import os
from pathlib import Path
import subprocess
import zipfile

root = Path(__file__).resolve().parents[1]
os.chdir(root)
dist = root / "dist"
source = dist / "Aevor-source.zip"
portable = dist / "Aevor-Windows-x64.zip"
paths = (
    subprocess.check_output(
        ["git", "ls-files", "--cached", "--others", "--exclude-standard", "-z"]
    )
    .decode()
    .split("\0")
)
included = {"README.md", "CHANGELOG.md", ".gitignore", "pytest.ini", "requirements.txt"}
with zipfile.ZipFile(source, "w", zipfile.ZIP_DEFLATED) as archive:
    for name in sorted(set(paths)):
        if name in included or name.startswith(
            ("apps/", "docs/", "installers/", "scripts/", "shared/")
        ):
            archive.write(name, "Aevor/" + name)
    for name in ["gradlew", "gradlew.bat", "gradle/wrapper/gradle-wrapper.jar"]:
        path = Path("apps/android/android") / name
        if path.exists() and path.as_posix() not in paths:
            archive.write(path, "Aevor/" + path.as_posix())
with zipfile.ZipFile(portable, "w", zipfile.ZIP_DEFLATED, compresslevel=4) as archive:
    for path in sorted((dist / "Aevor").rglob("*")):
        if path.is_file():
            archive.write(path, path.relative_to(dist))
for path in [source, portable]:
    with zipfile.ZipFile(path) as archive:
        assert archive.testzip() is None
with (dist / "SHA256SUMS.txt").open("w", encoding="ascii") as output:
    for path in [
        dist / "Aevor.apk",
        dist / "Aevor-armv7.apk",
        dist / "Aevor-x86_64.apk",
        dist / "AevorSetup.exe",
        dist / "Aevor/Aevor.exe",
        portable,
        source,
    ]:
        with path.open("rb") as stream:
            output.write(
                hashlib.file_digest(stream, "sha256").hexdigest()
                + "  "
                + path.relative_to(dist).as_posix()
                + "\n"
            )

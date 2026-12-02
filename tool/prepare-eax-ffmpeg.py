"""Prepare the pinned Windows x64 FFmpeg used for local media operations."""
import hashlib
from pathlib import Path
import shutil
import tempfile
import urllib.request
import zipfile

WHEEL = "https://files.pythonhosted.org/packages/d9/07/73b19acba7237928a8199c5526d9370b842bf51db457c4cbe835d7d2b9cd/imageio_ffmpeg-0.8.2-py3-none-win_amd64.whl"
WHEEL_HASH = "c5d528e1daa9c17c71d7a600c31e1a0983ca739a20dd014159b2b7431b0b1ea7"
EXE_HASH = "3256173f3f8bffd7df12227c68adf68025edb1832273a9530688a7bb1ed8edec"
TARGET = Path(__file__).resolve().parents[1] / "native/bin/ffmpeg.exe"

def digest(path):
    with path.open("rb") as stream:
        h = hashlib.sha256()
        for chunk in iter(lambda: stream.read(1 << 20), b""):
            h.update(chunk)
        return h.hexdigest()

def prepare():
    TARGET.parent.mkdir(exist_ok=True, parents=True)
    if TARGET.exists() and digest(TARGET) == EXE_HASH:
        return
    with tempfile.TemporaryDirectory(dir=TARGET.parent) as stage:
        archive = Path(stage) / "ffmpeg.whl"
        urllib.request.urlretrieve(WHEEL, archive)
        if digest(archive) != WHEEL_HASH:
            raise ValueError("FFmpeg wheel checksum mismatch")
        candidate = Path(stage) / "ffmpeg.exe"
        with zipfile.ZipFile(archive) as z:
            with z.open("imageio_ffmpeg/binaries/ffmpeg-win-x86_64-v9.0.2.exe") as src, candidate.open("wb") as dst:
                shutil.copyfileobj(src, dst)
        if digest(candidate) != EXE_HASH:
            raise ValueError("FFmpeg executable checksum mismatch")
        candidate.replace(TARGET)

if __name__ == "__main__":
    prepare()

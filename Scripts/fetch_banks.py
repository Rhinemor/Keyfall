"""Restore the shared Keyfall GM bank from a published portable ZIP."""
import argparse
from hashlib import sha256
from pathlib import Path
import shutil
import tempfile
import urllib.request
from zipfile import ZipFile

ROOT = Path(__file__).resolve().parents[1]
BANKS = ROOT / "Resources" / "Banks"
URL = "https://github.com/Rhinemor/Keyfall/releases/download/v1.0.2/Keyfall-1.0.2-Windows-arm64.zip"
ARCHIVES = {
    # 1.0.2
    "6528d55ba45caf93a282698355dccff0fd1d1c406b0e4e666a23f3c7ce20fbbf",
    "ec8379a82ed92c725b2c956dea82a5d0bcba427f32be3b588be54c01520a2014",
    # 1.0.1 uses the same bank files.
    "f164a756dfe1be987bab4bb19cdec5f760b289a8950ab6a7992536d9ddea01a9",
    "62b17385b6d3cc124f765c2bb1c9b2d8dfd70a6d6be44bc5e78ed68ea04de43f",
}


def digest(path):
    h = sha256()
    with path.open("rb") as stream:
        for chunk in iter(lambda: stream.read(1024 * 1024), b""):
            h.update(chunk)
    return h.hexdigest()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("zip", nargs="?", type=Path, help="Local 1.0.2 or 1.0.1 portable ZIP, either Windows architecture")
    args = parser.parse_args()
    pairs = [line.split() for line in (BANKS / "SHA256SUMS.txt").read_text().splitlines()]
    missing = []
    for expected, name in pairs:
        path = BANKS / name
        if not path.is_file():
            missing.append((expected, name))
        elif digest(path) != expected:
            raise SystemExit(f"Local file differs, leaving it untouched: {path}")
    if not missing:
        print("All 16 SoundFont files are present and verified.")
        return
    with tempfile.TemporaryDirectory(dir=BANKS) as tmp:
        folder = Path(tmp)
        archive = args.zip
        if not archive:
            archive = folder / "Keyfall.zip"
            print(f"Downloading GM instruments from {URL}", flush=True)
            with urllib.request.urlopen(URL, timeout=90) as response, archive.open("wb") as stream:
                shutil.copyfileobj(response, stream)
        if digest(archive) not in ARCHIVES:
            raise SystemExit("Expected an unmodified Keyfall 1.0.2 or 1.0.1 portable ZIP.")
        with ZipFile(archive) as source:
            for expected, name in missing:
                with source.open(f"Keyfall/Resources/Banks/{name}") as data, (folder / name).open("wb") as dest:
                    shutil.copyfileobj(data, dest)
                if digest(folder / name) != expected:
                    raise SystemExit(f"Checksum mismatch: {name}")
        for _, name in missing:
            (folder / name).replace(BANKS / name)
        print(f"Installed {len(missing)} verified SoundFont files.")


if __name__ == "__main__":
    main()

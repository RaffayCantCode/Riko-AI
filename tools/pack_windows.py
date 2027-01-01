"""Create the Explorer-compatible Windows asset from a clean release stage."""

import hashlib
import json
import sys
from pathlib import Path
from zipfile import ZIP_DEFLATED, ZipFile

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from brain.model_setup import MODEL_ASSET, MODEL_SHA256


def pack(stage: Path, output: Path) -> None:
    required = ["Riko.exe", "brain/server/brain_server.exe", "brain/ollama/ollama.exe", "brain/Notice.txt"]
    for name in required:
        if not (stage / name).is_file():
            raise FileNotFoundError(name)

    models = stage / "brain/ollama/models"
    manifests = [path for path in (models / "manifests").rglob("*") if path.is_file()]
    if len(manifests) != 1:
        raise ValueError("Expected exactly one bundled model manifest")

    image = json.loads(manifests[0].read_bytes())
    layer, = [item for item in image["layers"] if item["mediaType"].endswith(".model")]
    if layer["digest"] != f"sha256:{MODEL_SHA256}":
        raise ValueError("Release asset and model pin disagree")
    if any(path.stat().st_size > 64 * 1024**2 for path in (models / "blobs").iterdir()):
        raise ValueError("Model weights must be staged as a separate release asset")
    weights = output.parent / MODEL_ASSET
    if not weights.exists() or weights.stat().st_size != layer["size"]:
        raise ValueError("Missing release weights")
    with weights.open("rb") as file:
        if hashlib.file_digest(file, "sha256").hexdigest() != MODEL_SHA256:
            raise ValueError("Model failed SHA-256 verification")

    # Keep the last good ZIP available if compression or verification fails.
    pending = output.with_suffix(".zip.part")
    with ZipFile(pending, "w", compression=ZIP_DEFLATED, compresslevel=9) as archive:
        for path in sorted(stage.rglob("*")):
            if path.is_file():
                archive.write(path, path.relative_to(stage).as_posix())
    with ZipFile(pending) as archive:
        corrupt = archive.testzip()
        if corrupt:
            raise ValueError(f"Failed ZIP integrity check for {corrupt}")
    pending.replace(output)


if __name__ == "__main__":
    pack(Path(sys.argv[1]), Path(sys.argv[2]))

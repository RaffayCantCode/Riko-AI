"""Create the Explorer-compatible Windows asset from a clean release stage."""

import sys
from pathlib import Path
from zipfile import ZIP_DEFLATED, ZipFile


def pack(stage: Path, output: Path) -> None:
    required = ["Riko.exe", "brain_server.exe", "ollama/ollama.exe", "Notice.txt"]
    for name in required:
        if not (stage / name).is_file():
            raise FileNotFoundError(name)

    models = stage / "ollama/models"
    manifests = [path for path in (models / "manifests").rglob("*") if path.is_file()]
    if len(manifests) != 1:
        raise ValueError("Expected exactly one bundled model manifest")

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

"""Create the Explorer-compatible Windows asset from a clean release stage."""

import shutil
import sys
import zlib
from pathlib import Path
from zipfile import ZIP_DEFLATED, ZipFile, ZipInfo


def add_file(archive: ZipFile, stage: Path, path: Path) -> None:
    name = path.relative_to(stage).as_posix()
    if not name.startswith("ollama/models/blobs/") or path.stat().st_size < 64 * 1024**2:
        archive.write(path, name)
        return

    # Quantized weights have few long matches. Filter short matches, keeping
    # ordinary Deflate so Explorer and the Python updater can both unpack it.
    info = ZipInfo.from_file(path, name)
    info.compress_type = ZIP_DEFLATED
    with archive.open(info, "w") as member, path.open("rb") as source:
        # CPython exposes no public strategy setting. Other implementations
        # can fall back to the archive compressor without changing the format.
        if hasattr(member, "_compressor"):
            member._compressor = zlib.compressobj(9, zlib.DEFLATED, -15, 9, zlib.Z_FILTERED)
        shutil.copyfileobj(source, member, length=1024**2)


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
                add_file(archive, stage, path)
    with ZipFile(pending) as archive:
        corrupt = archive.testzip()
        if corrupt:
            raise ValueError(f"Failed ZIP integrity check for {corrupt}")
    pending.replace(output)


if __name__ == "__main__":
    pack(Path(sys.argv[1]), Path(sys.argv[2]))

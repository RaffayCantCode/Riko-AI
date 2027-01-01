"""Model verification (streaming SHA-256) and manual GGUF compatibility validation/import."""

import hashlib
import json
from pathlib import Path
import shutil
import struct
import threading
from typing import Any, Callable, Dict, Optional, Tuple

from brain.version import BUNDLED_MODEL, MODEL_SHA256

HASH_CHUNK = 1024 * 1024  # 1 MiB streaming buffer (low RAM, fast disk read)
MIN_GGUF_BYTES = 16 * 1024 * 1024  # 16 MiB minimum for real quantized LLMs


def compute_sha256(
    path: Path,
    cancel_event: Optional[threading.Event] = None,
    progress_cb: Optional[Callable[[int, int], None]] = None,
) -> Optional[str]:
    """Stream-hash a file in 1 MiB chunks. Returns None if cancelled."""
    if not path.is_file():
        return None
    total = path.stat().st_size
    hasher = hashlib.sha256()
    done = 0
    with path.open("rb") as src:
        while True:
            if cancel_event and cancel_event.is_set():
                return None
            block = src.read(HASH_CHUNK)
            if not block:
                break
            hasher.update(block)
            done += len(block)
            if progress_cb:
                progress_cb(done, total)
    return hasher.hexdigest()


def verify_sha256(
    path: Path,
    expected_size: int,
    expected_digest: str,
    cancel_event: Optional[threading.Event] = None,
    progress_cb: Optional[Callable[[int, int], None]] = None,
) -> bool:
    """Verify file size and streaming SHA-256 digest without loading into RAM."""
    if not path.is_file():
        return False
    try:
        if path.stat().st_size != expected_size:
            return False
    except OSError:
        return False
    digest = compute_sha256(path, cancel_event=cancel_event, progress_cb=progress_cb)
    return digest == expected_digest


def validate_gguf_file(
    path: Path,
    min_size_bytes: int = MIN_GGUF_BYTES,
) -> Tuple[bool, str, Dict[str, Any]]:
    """Validate that a user-selected file is a real, compatible GGUF model file."""
    if not path.exists():
        return False, "Selected file does not exist.", {}
    if not path.is_file():
        return False, "Selected path is not a file.", {}
    if path.suffix.lower() != ".gguf":
        return False, "Please select a .gguf AI model file.", {}

    try:
        size = path.stat().st_size
    except OSError:
        return False, "Cannot read the selected model file.", {}

    if size < min_size_bytes:
        return False, "File is too small to be a valid GGUF language model.", {}

    try:
        with path.open("rb") as f:
            header = f.read(24)
    except OSError:
        return False, "Cannot open the selected file for reading.", {}

    if len(header) < 24:
        return False, "File is truncated or corrupted (incomplete GGUF header).", {}

    magic = header[:4]
    if magic != b"GGUF":
        return False, "Not a valid GGUF model file (invalid GGUF signature).", {}

    version, tensor_count, metadata_kv_count = struct.unpack("<IQQ", header[4:24])
    if version not in (2, 3):
        return False, f"Unsupported GGUF format version ({version}). Expected version 2 or 3.", {}
    if tensor_count == 0 or tensor_count > 100_000:
        return False, "GGUF file appears corrupted (invalid tensor count).", {}
    if metadata_kv_count > 100_000:
        return False, "GGUF file appears corrupted (invalid metadata header).", {}

    return True, "Valid GGUF model file.", {
        "size": size,
        "gguf_version": version,
        "tensor_count": tensor_count,
        "metadata_kv_count": metadata_kv_count,
        "name": path.name,
    }


def _atomic_copy_and_hash(src: Path, dest_dir: Path) -> Tuple[str, int, Path]:
    """Stream-copy src to a temp file while computing SHA-256, then atomically rename."""
    dest_dir.mkdir(parents=True, exist_ok=True)
    tmp_path = dest_dir / f".import-{src.name}.tmp"
    hasher = hashlib.sha256()
    total = 0
    try:
        with src.open("rb") as fin, tmp_path.open("wb") as fout:
            while True:
                buf = fin.read(HASH_CHUNK)
                if not buf:
                    break
                fout.write(buf)
                hasher.update(buf)
                total += len(buf)
        digest = hasher.hexdigest()
        final_blob = dest_dir / f"sha256-{digest}"
        if not final_blob.is_file() or final_blob.stat().st_size != total:
            tmp_path.replace(final_blob)
        else:
            tmp_path.unlink(missing_ok=True)
        return digest, total, final_blob
    except BaseException:
        tmp_path.unlink(missing_ok=True)
        raise


def import_manual_gguf(
    gguf_path: Path,
    cache: Path,
    seed: Optional[Path] = None,
    min_size_bytes: int = MIN_GGUF_BYTES,
) -> Tuple[bool, str, str]:
    """Validate and safely install a local GGUF model into Ollama's cache.

    Never overwrites an existing working model with an incomplete file.
    Returns (ok, message, installed_model_tag).
    """
    ok, msg, _info = validate_gguf_file(gguf_path, min_size_bytes=min_size_bytes)
    if not ok:
        return False, msg, ""

    blobs_dir = cache / "blobs"
    try:
        digest, size, _blob_path = _atomic_copy_and_hash(gguf_path, blobs_dir)
    except OSError as exc:
        return False, f"Failed to copy model file: {exc}", ""

    # Prepare manifest + metadata layers
    name, tag = BUNDLED_MODEL.split(":")
    seed_manifest = (seed / "manifests/registry.ollama.ai/library" / name / tag) if seed else None

    if seed_manifest and seed_manifest.is_file():
        image = json.loads(seed_manifest.read_bytes())
        # Ensure non-weight seed metadata blobs (config, template, params) exist in cache
        for layer in [image["config"], *image["layers"]]:
            if layer.get("mediaType") == "application/vnd.ollama.image.model":
                continue
            ldigest = layer["digest"].removeprefix("sha256:")
            src_blob = seed / "blobs" / f"sha256-{ldigest}"
            dst_blob = blobs_dir / f"sha256-{ldigest}"
            if src_blob.is_file() and not dst_blob.is_file():
                pending = dst_blob.with_suffix(".tmp")
                shutil.copyfile(src_blob, pending)
                pending.replace(dst_blob)

        if digest == MODEL_SHA256:
            # Exact match for the official bundled Llama 3.2 3B weights!
            target = cache / "manifests/registry.ollama.ai/library" / name / tag
            target.parent.mkdir(parents=True, exist_ok=True)
            pending = target.with_suffix(".tmp")
            pending.write_bytes(seed_manifest.read_bytes())
            pending.replace(target)
            return True, "Verified and installed Llama 3.2 3B from local file.", BUNDLED_MODEL

        # Custom GGUF: create an independent `riko-custom:latest` manifest without touching bundled manifest
        custom_layers = []
        for layer in image["layers"]:
            if layer.get("mediaType") == "application/vnd.ollama.image.model":
                custom_layers.append({
                    "mediaType": "application/vnd.ollama.image.model",
                    "digest": f"sha256:{digest}",
                    "size": size,
                })
            else:
                custom_layers.append(layer)
        custom_image = {
            "schemaVersion": image.get("schemaVersion", 2),
            "mediaType": image.get("mediaType", "application/vnd.docker.distribution.manifest.v2+json"),
            "config": image["config"],
            "layers": custom_layers,
        }
        target = cache / "manifests/registry.ollama.ai/library/riko-custom/latest"
        target.parent.mkdir(parents=True, exist_ok=True)
        pending = target.with_suffix(".tmp")
        pending.write_text(json.dumps(custom_image), encoding="utf-8")
        pending.replace(target)
        return True, f"Imported '{gguf_path.name}' as local model.", "riko-custom:latest"

    # Fallback when running without a bundled seed folder: create a minimal Ollama manifest
    config_obj = {
        "model_format": "gguf",
        "model_family": "llama",
        "model_type": "custom",
        "file_type": "Q4_K_M",
        "architecture": "amd64",
        "os": "linux",
        "rootfs": {"type": "layers", "diff_ids": [f"sha256:{digest}"]},
    }
    config_bytes = json.dumps(config_obj).encode("utf-8")
    config_digest = hashlib.sha256(config_bytes).hexdigest()
    config_blob = blobs_dir / f"sha256-{config_digest}"
    pending_cfg = config_blob.with_suffix(".tmp")
    pending_cfg.write_bytes(config_bytes)
    pending_cfg.replace(config_blob)

    custom_image = {
        "schemaVersion": 2,
        "mediaType": "application/vnd.docker.distribution.manifest.v2+json",
        "config": {
            "mediaType": "application/vnd.docker.container.image.v1+json",
            "digest": f"sha256:{config_digest}",
            "size": len(config_bytes),
        },
        "layers": [
            {
                "mediaType": "application/vnd.ollama.image.model",
                "digest": f"sha256:{digest}",
                "size": size,
            }
        ],
    }
    target = cache / "manifests/registry.ollama.ai/library/riko-custom/latest"
    target.parent.mkdir(parents=True, exist_ok=True)
    pending = target.with_suffix(".tmp")
    pending.write_text(json.dumps(custom_image), encoding="utf-8")
    pending.replace(target)
    return True, f"Imported '{gguf_path.name}' as local model.", "riko-custom:latest"

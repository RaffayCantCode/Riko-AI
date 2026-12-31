"""Install the default Ollama image in a per-user cache on first launch."""

import asyncio
import atexit
import hashlib
import json
import os
import shutil
from pathlib import Path

import httpx

from brain.version import BUNDLED_MODEL, GITHUB_REPO, MODEL_SHA256

# Pin the original release: app updates must not cause another model download.
MODEL_ASSET = "Riko-Llama-3.2-3B.gguf"
MODEL_URL = f"https://github.com/{GITHUB_REPO}/releases/download/v1.0.0/{MODEL_ASSET}"
CHUNK = 512 * 1024


class ModelSetup:
    def __init__(self, seed: Path, cache: Path):
        self.seed = seed
        self.cache = cache
        self.state = "waiting"
        self.received = 0
        self.total = 0
        self.error = ""
        self._active_partial: Path | None = None
        atexit.register(self.cleanup_incomplete)

    def snapshot(self) -> dict:
        return {"state": self.state, "received": self.received, "total": self.total, "error": self.error}

    def cleanup_incomplete(self) -> None:
        """Delete any partial/incomplete model files if a download was cancelled or interrupted."""
        if self.state == "ready":
            return
        try:
            if self._active_partial and self._active_partial.exists():
                self._active_partial.unlink(missing_ok=True)
            self._active_partial = None
            if not self.cache.exists():
                return
            # Remove any .part or .tmp files left anywhere in the model cache
            for pattern in ("*.part", "*.tmp"):
                for leftover in self.cache.rglob(pattern):
                    leftover.unlink(missing_ok=True)
            # If the target manifest is not installed yet, wipe incomplete blobs so nothing half-installed remains
            name, tag = BUNDLED_MODEL.split(":")
            manifest = self.cache / "manifests/registry.ollama.ai/library" / name / tag
            if not manifest.is_file():
                blobs = self.cache / "blobs"
                if blobs.exists():
                    shutil.rmtree(blobs, ignore_errors=True)
        except OSError:
            pass

    @staticmethod
    def matches(path: Path, size: int, digest: str) -> bool:
        if not path.is_file() or path.stat().st_size != size:
            return False
        with path.open("rb") as src:
            return hashlib.file_digest(src, "sha256").hexdigest() == digest

    async def fetch(self, dest: Path) -> None:
        # Always start clean so cancelled/aborted downloads never leave partial files behind.
        partial = self.cache / (dest.name + ".part")
        partial.unlink(missing_ok=True)
        self._active_partial = partial
        self.received = 0
        self.state = "downloading"
        try:
            async with httpx.AsyncClient(follow_redirects=True, timeout=45) as client:
                async with client.stream("GET", MODEL_URL) as res:
                    res.raise_for_status()
                    with partial.open("wb") as file:
                        async for chunk in res.aiter_bytes(CHUNK):
                            if self.received + len(chunk) > self.total:
                                raise ValueError("Model exceeds expected size")
                            file.write(chunk)
                            self.received += len(chunk)

            self.state = "verifying"
            if not await asyncio.to_thread(self.matches, partial, self.total, MODEL_SHA256):
                partial.unlink(missing_ok=True)
                raise ValueError("Incomplete or damaged weights")
            partial.replace(dest)
            self._active_partial = None
        except BaseException:
            partial.unlink(missing_ok=True)
            self._active_partial = None
            raise

    async def install(self) -> None:
        if self.state not in ("waiting", "error"):
            return
        self.error = ""
        self.state = "verifying"
        # Clean up any leftover partial files from a previous hard-killed download
        self.cleanup_incomplete()
        try:
            name, tag = BUNDLED_MODEL.split(":")
            manifest = Path("manifests/registry.ollama.ai/library") / name / tag
            raw = (self.seed / manifest).read_bytes()
            image = json.loads(raw)
            weights, = [x for x in image["layers"] if x["mediaType"] == "application/vnd.ollama.image.model"]
            if weights["digest"] != f"sha256:{MODEL_SHA256}":
                raise ValueError("Unexpected model")
            self.total = weights["size"]
            blobs = self.cache / "blobs"
            blobs.mkdir(parents=True, exist_ok=True)
            target = self.cache / manifest
            target.parent.mkdir(parents=True, exist_ok=True)

            for layer in [image["config"], *image["layers"]]:
                digest = layer["digest"].removeprefix("sha256:")
                if len(digest) != 64 or any(c not in "0123456789abcdef" for c in digest):
                    raise ValueError("Invalid layer")
                blob = blobs / ("sha256-" + digest)
                if layer == weights:
                    if not await asyncio.to_thread(self.matches, blob, self.total, digest):
                        target.unlink(missing_ok=True)
                        await self.fetch(blob)
                else:
                    data = (self.seed / "blobs" / blob.name).read_bytes()
                    if hashlib.sha256(data).hexdigest() != digest:
                        raise ValueError("Damaged metadata")
                    if not blob.exists() or blob.read_bytes() != data:
                        pending = blob.with_suffix(".tmp")
                        pending.write_bytes(data)
                        pending.replace(blob)

            # The manifest is the last thing Ollama sees, after every blob is complete.
            if not target.exists() or target.read_bytes() != raw:
                pending = target.with_suffix(".tmp")
                pending.write_bytes(raw)
                pending.replace(target)
            self.received = self.total
            self.state = "ready"
        except asyncio.CancelledError:
            self.cleanup_incomplete()
            raise
        except httpx.HTTPError:
            self.cleanup_incomplete()
            self.error = "Check your internet connection and retry."
            self.state = "error"
        except OSError:
            self.cleanup_incomplete()
            self.error = "Check free disk space and folder access, then retry."
            self.state = "error"
        except (ValueError, KeyError, TypeError):
            self.cleanup_incomplete()
            self.error = "Model check failed. Retry or extract the app again."
            self.state = "error"


def bundled_setup(model: str, endpoint: str) -> ModelSetup | None:
    if (model == BUNDLED_MODEL and endpoint == "http://127.0.0.1:11439"
            and os.getenv("RIKO_MODEL_SEED") and os.getenv("OLLAMA_MODELS")):
        return ModelSetup(Path(os.environ["RIKO_MODEL_SEED"]), Path(os.environ["OLLAMA_MODELS"]))
    return None

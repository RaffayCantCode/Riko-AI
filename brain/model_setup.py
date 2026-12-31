"""Install the default Ollama image in a per-user cache on first launch."""

import asyncio
import hashlib
import json
import os
from pathlib import Path

import httpx

from brain.version import BUNDLED_MODEL, GITHUB_REPO, MODEL_SHA256

# Pin the original release: app updates must not cause another model download.
MODEL_ASSET = "Riko-Llama-3.2-1B-Instruct-Q4_K_M.gguf"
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

    def snapshot(self) -> dict:
        return {"state": self.state, "received": self.received, "total": self.total, "error": self.error}

    @staticmethod
    def matches(path: Path, size: int, digest: str) -> bool:
        if not path.is_file() or path.stat().st_size != size:
            return False
        with path.open("rb") as src:
            return hashlib.file_digest(src, "sha256").hexdigest() == digest

    async def fetch(self, dest: Path) -> None:
        # Ollama can prune unreferenced files from blobs/ when it starts.
        partial = self.cache / (dest.name + ".part")
        offset = partial.stat().st_size if partial.exists() else 0
        if offset >= self.total:
            offset = 0
        self.received = offset
        self.state = "downloading"
        headers = {"Range": f"bytes={offset}-"} if offset else {}
        async with httpx.AsyncClient(follow_redirects=True, timeout=45) as client:
            async with client.stream("GET", MODEL_URL, headers=headers) as res:
                res.raise_for_status()
                if res.status_code == 200:
                    self.received = 0
                elif res.status_code != 206 or not res.headers.get("Content-Range", "").startswith(
                    f"bytes {offset}-"
                ):
                    raise ValueError("Invalid resume range")
                with partial.open("ab" if self.received else "wb") as file:
                    async for chunk in res.aiter_bytes(CHUNK):
                        if self.received + len(chunk) > self.total:
                            raise ValueError("Model exceeds expected size")
                        file.write(chunk)
                        self.received += len(chunk)

        self.state = "verifying"
        if not await asyncio.to_thread(self.matches, partial, self.total, MODEL_SHA256):
            if self.received >= self.total:
                partial.unlink(missing_ok=True)
            raise ValueError("Incomplete or damaged weights")
        partial.replace(dest)

    async def install(self) -> None:
        if self.state not in ("waiting", "error"):
            return
        self.error = ""
        self.state = "verifying"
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
        except httpx.HTTPError:
            self.error = "Check your internet connection and retry."
            self.state = "error"
        except OSError:
            self.error = "Check free disk space and folder access, then retry."
            self.state = "error"
        except (ValueError, KeyError, TypeError):
            self.error = "Model check failed. Retry or extract the app again."
            self.state = "error"


def bundled_setup(model: str, endpoint: str) -> ModelSetup | None:
    if (model == BUNDLED_MODEL and endpoint == "http://127.0.0.1:11439"
            and os.getenv("RIKO_MODEL_SEED") and os.getenv("OLLAMA_MODELS")):
        return ModelSetup(Path(os.environ["RIKO_MODEL_SEED"]), Path(os.environ["OLLAMA_MODELS"]))
    return None

"""Fast, resumable, parallel HTTP Range model downloader & installer.

Key optimizations over the legacy single-stream downloader:
- Streams directly to disk in 256 KiB buffers (low RAM & low CPU).
- Splits the 1.88 GiB weights file into 8 MiB segments downloaded in parallel
  via HTTP Range requests (206 Partial Content) across configurable connections
  (default 4), with automatic fallback to single-stream if a host doesn't support Range.
- Persists segment completion state in a tiny `<dest>.part.json` sidecar so
  interrupted or cancelled downloads resume cleanly across restarts, even if the
  user switches download provider or parallel connection count!
- Automatic per-segment retry with exponential backoff + provider failover in `auto` mode.
- Live shared token-bucket bandwidth limiter (`speed_limit_kbps`).
- Safe instant cancellation that cancels active HTTP requests, closes handles cleanly,
  preserves partial progress for resumption, and never overwrites a working model.
- Streaming SHA-256 verification before atomically moving weights into place.
"""

import asyncio
from collections import deque
import hashlib
import json
import math
import os
from pathlib import Path
import threading
import time
from typing import Any, Callable, Dict, List, Optional, Set, Tuple

import httpx

from brain.download_config import (
    MODEL_ASSET,
    DownloadPrefs,
    load_download_prefs,
    resolve_provider_chain,
    save_download_prefs,
)
from brain.model_verify import verify_sha256
from brain.version import BUNDLED_MODEL, MODEL_SHA256

STREAM_CHUNK = 256 * 1024        # 256 KiB HTTP read buffer
SEGMENT_SIZE = 8 * 1024 * 1024   # 8 MiB resumable segments
CANCELLED_MSG = "Download cancelled. A compatible AI model is required to use Riko AI."


class _BandwidthLimiter:
    """Async token-bucket limiter shared across all download workers (0 = unlimited)."""

    def __init__(self, get_limit_kbps: Callable[[], int]) -> None:
        self._get_limit_kbps = get_limit_kbps
        self._lock = asyncio.Lock()
        self._tokens = 0.0
        self._last = time.monotonic()

    async def acquire(self, num_bytes: int) -> None:
        if num_bytes <= 0:
            return
        remaining = float(num_bytes)
        while remaining > 0.0:
            limit_kbps = self._get_limit_kbps()
            if limit_kbps <= 0:
                async with self._lock:
                    self._last = time.monotonic()
                    self._tokens = 0.0
                return
            rate_bps = float(limit_kbps) * 1024.0
            # Pace in small slices so even a single 256 KiB OS read respects tight limits smoothly
            slice_bytes = min(remaining, max(8192.0, min(rate_bps * 0.15, 65536.0)))
            wait_s = 0.0
            async with self._lock:
                now = time.monotonic()
                elapsed = max(0.0, now - self._last)
                self._last = now
                burst = max(slice_bytes, min(rate_bps * 0.25, 65536.0))
                self._tokens = min(burst, self._tokens + elapsed * rate_bps)
                if self._tokens >= slice_bytes:
                    self._tokens -= slice_bytes
                    remaining -= slice_bytes
                    continue
                needed = slice_bytes - self._tokens
                wait_s = min(0.25, max(0.005, needed / rate_bps))
            await asyncio.sleep(wait_s)


class ModelSetup:
    def __init__(self, seed: Path, cache: Path, prefs: Optional[DownloadPrefs] = None):
        self.seed = seed
        self.cache = cache
        self.prefs = prefs or load_download_prefs()

        self.state = "waiting"  # waiting | verifying | downloading | ready | cancelled | failed | not_installed
        self.received = 0
        self.total = 0
        self.error = ""
        self.message = ""
        self.active_provider_id = ""
        self.active_provider_label = ""
        self.active_connections = 0
        self.retry_attempt = 0
        self.can_resume = False
        self.partial_bytes = 0
        self.model_installed = False

        self._speed_bps = 0.0
        self._speed_samples: deque[Tuple[float, int]] = deque(maxlen=40)
        self._verify_done = 0
        self._verify_total = 0

        self._install_lock = asyncio.Lock()
        self._cancel_event = threading.Event()
        self._active_tasks: Set[asyncio.Task] = set()
        self._file_lock = threading.Lock()
        self._active_file = None

        self.inspect_local_state()

    def _read_chunk_size(self) -> int:
        """Use smaller read chunks when bandwidth-throttled so speed stays smooth & accurate."""
        limit_kbps = self.prefs.speed_limit_kbps
        if limit_kbps <= 0:
            return STREAM_CHUNK
        return max(16 * 1024, min(STREAM_CHUNK, (limit_kbps * 1024) // 8))

    def _manifest_rel(self) -> Path:
        name, tag = BUNDLED_MODEL.split(":")
        return Path("manifests/registry.ollama.ai/library") / name / tag

    def _weights_spec(self) -> Optional[Tuple[int, str, Path, Path]]:
        seed_manifest = self.seed / self._manifest_rel()
        if not seed_manifest.is_file():
            return None
        try:
            image = json.loads(seed_manifest.read_bytes())
            weights, = [x for x in image["layers"] if x["mediaType"] == "application/vnd.ollama.image.model"]
            digest = weights["digest"].removeprefix("sha256:")
            size = int(weights["size"])
            dest_blob = self.cache / "blobs" / f"sha256-{digest}"
            dest_manifest = self.cache / self._manifest_rel()
            return size, digest, dest_blob, dest_manifest
        except Exception:
            return None

    def _part_paths(self, dest: Path) -> Tuple[Path, Path]:
        part = self.cache / f"{dest.name}.part"
        meta = self.cache / f"{dest.name}.part.json"
        return part, meta

    def inspect_local_state(self) -> None:
        """Fast non-destructive check for existing installed model OR resumable partial download."""
        spec = self._weights_spec()
        if not spec:
            self.model_installed = False
            self.can_resume = False
            self.partial_bytes = 0
            return
        size, digest, dest_blob, dest_manifest = spec
        self.total = size

        if dest_manifest.is_file() and dest_blob.is_file():
            try:
                if dest_blob.stat().st_size == size:
                    self.model_installed = True
                    self.received = size
                    self.can_resume = False
                    self.partial_bytes = 0
                    self.state = "ready"
                    return
            except OSError:
                pass

        self.model_installed = False
        part, meta = self._part_paths(dest_blob)
        saved_bytes = self._measure_resumable_bytes(part, meta, size, digest)
        self.partial_bytes = saved_bytes
        self.can_resume = saved_bytes > 0
        if self.state == "waiting" and self.can_resume:
            self.received = saved_bytes

    def _measure_resumable_bytes(self, part: Path, meta: Path, expected_size: int, expected_digest: str) -> int:
        if not part.is_file():
            return 0
        try:
            file_size = part.stat().st_size
        except OSError:
            return 0
        if file_size <= 0 or file_size > expected_size:
            return 0

        if meta.is_file():
            try:
                data = json.loads(meta.read_text(encoding="utf-8"))
                if (
                    data.get("sha256") == expected_digest
                    and int(data.get("total", 0)) == expected_size
                    and int(data.get("chunk_size", 0)) > 0
                ):
                    chunk_size = int(data["chunk_size"])
                    done_segments = set(int(i) for i in data.get("done", []))
                    total_segments = math.ceil(expected_size / chunk_size)
                    acc = 0
                    for idx in done_segments:
                        if 0 <= idx < total_segments:
                            seg_start = idx * chunk_size
                            seg_end = min(expected_size, seg_start + chunk_size)
                            acc += seg_end - seg_start
                    return min(acc, expected_size)
            except Exception:
                return 0
        # Legacy single-stream partial file (no sidecar): resumable prefix
        return file_size

    def update_prefs(self, updates: Dict[str, Any]) -> DownloadPrefs:
        merged = self.prefs.to_dict()
        merged.update(updates)
        self.prefs = save_download_prefs(DownloadPrefs.from_dict(merged))
        return self.prefs

    def _record_progress(self, added_bytes: int) -> None:
        self.received = min(self.total, self.received + added_bytes) if self.total > 0 else self.received + added_bytes
        now = time.monotonic()
        self._speed_samples.append((now, added_bytes))
        cutoff = now - 3.5
        while self._speed_samples and self._speed_samples[0][0] < cutoff:
            self._speed_samples.popleft()
        if len(self._speed_samples) >= 2:
            span = max(0.25, now - self._speed_samples[0][0])
            window_bytes = sum(b for _, b in self._speed_samples)
            instant = window_bytes / span
            self._speed_bps = instant if self._speed_bps <= 0 else (0.7 * self._speed_bps + 0.3 * instant)
        elif added_bytes > 0:
            self._speed_bps = max(self._speed_bps, float(added_bytes))

    def snapshot(self) -> Dict[str, Any]:
        pct = 0.0
        if self.state == "ready":
            pct = 100.0
        elif self.state == "verifying" and self._verify_total > 0:
            pct = round(100.0 * self._verify_done / self._verify_total, 1)
        elif self.total > 0:
            pct = round(min(99.9, 100.0 * self.received / self.total), 1)

        speed = int(self._speed_bps) if self.state == "downloading" else 0
        eta = -1
        if self.state == "downloading" and speed > 1024 and self.total > self.received:
            eta = int((self.total - self.received) / speed)

        return {
            "state": self.state,
            "received": self.received,
            "total": self.total,
            "percent": pct,
            "speed_bps": speed,
            "eta_seconds": eta,
            "provider": self.active_provider_id or self.prefs.provider,
            "provider_label": self.active_provider_label,
            "active_connections": self.active_connections if self.state == "downloading" else 0,
            "retry_attempt": self.retry_attempt,
            "can_resume": self.can_resume,
            "partial_bytes": self.partial_bytes,
            "model_installed": self.model_installed,
            "error": self.error,
            "message": self.message,
        }

    def cancel(self, preserve_partial: bool = True) -> Dict[str, Any]:
        """Immediately stop active download safely and preserve partial files for resume."""
        self._cancel_event.set()
        for task in list(self._active_tasks):
            if not task.done():
                task.cancel()
        self.active_connections = 0
        self._speed_bps = 0.0
        self._speed_samples.clear()

        if self.state != "ready":
            if not preserve_partial:
                self._discard_partial()
            self.inspect_local_state()
            if not self.model_installed:
                self.state = "cancelled"
                self.error = CANCELLED_MSG
                self.message = CANCELLED_MSG
        return self.snapshot()

    def _discard_partial(self) -> None:
        spec = self._weights_spec()
        if not spec:
            return
        _, _, dest_blob, _ = spec
        part, meta = self._part_paths(dest_blob)
        for p in (part, meta):
            try:
                p.unlink(missing_ok=True)
            except OSError:
                pass
        self.can_resume = False
        self.partial_bytes = 0

    def cleanup_incomplete(self) -> None:
        """Safe shutdown handler: cancels active requests while preserving resumable partial files."""
        if self.state == "ready":
            return
        self._cancel_event.set()
        with self._file_lock:
            if self._active_file is not None:
                try:
                    self._active_file.flush()
                    self._active_file.close()
                except OSError:
                    pass
                self._active_file = None
        if not self.prefs.auto_resume:
            self._discard_partial()

    def _save_meta(self, meta_path: Path, digest: str, total: int, chunk_size: int, done_set: Set[int]) -> None:
        payload = {
            "sha256": digest,
            "total": total,
            "chunk_size": chunk_size,
            "done": sorted(done_set),
        }
        tmp = meta_path.with_suffix(".tmp")
        tmp.write_text(json.dumps(payload), encoding="utf-8")
        tmp.replace(meta_path)

    async def _probe_provider(
        self, client: httpx.AsyncClient, url: str
    ) -> Tuple[bool, bool]:
        """Returns (reachable, supports_range) using a tiny 1-byte Range request."""
        try:
            async with client.stream("GET", url, headers={"Range": "bytes=0-0"}) as res:
                if res.status_code == 206:
                    return True, True
                if res.status_code == 200:
                    return True, False
                res.raise_for_status()
                return True, False
        except httpx.HTTPError:
            return False, False

    async def _download_parallel_segments(
        self,
        client: httpx.AsyncClient,
        providers: List[Dict[str, str]],
        part: Path,
        meta: Path,
        digest: str,
        total: int,
        resume: bool,
    ) -> None:
        chunk_size = SEGMENT_SIZE
        total_segments = math.ceil(total / chunk_size)
        done_segments: Set[int] = set()

        if resume and part.is_file() and meta.is_file():
            try:
                saved = json.loads(meta.read_text(encoding="utf-8"))
                if (
                    saved.get("sha256") == digest
                    and int(saved.get("total", 0)) == total
                    and int(saved.get("chunk_size", 0)) == chunk_size
                    and part.stat().st_size == total
                ):
                    done_segments = {
                        int(i) for i in saved.get("done", [])
                        if 0 <= int(i) < total_segments
                    }
            except Exception:
                done_segments = set()

        # Prepare target sparse/pre-sized .part file without overwriting an existing valid resume file
        if not done_segments or not part.is_file() or part.stat().st_size != total:
            done_segments = set()
            with part.open("wb") as f:
                if total > 0:
                    f.seek(total - 1)
                    f.write(b"\x00")
            self._save_meta(meta, digest, total, chunk_size, done_segments)

        # Compute already-completed bytes accurately
        completed_bytes = 0
        for idx in done_segments:
            s_start = idx * chunk_size
            completed_bytes += min(total, s_start + chunk_size) - s_start
        self.received = completed_bytes
        self.partial_bytes = completed_bytes
        self.can_resume = completed_bytes > 0

        pending_queue: asyncio.Queue[int] = asyncio.Queue()
        for idx in range(total_segments):
            if idx not in done_segments:
                pending_queue.put_nowait(idx)

        if pending_queue.empty():
            return

        limiter = _BandwidthLimiter(lambda: self.prefs.speed_limit_kbps)
        max_workers = max(1, min(self.prefs.max_connections, pending_queue.qsize()))
        provider_idx = 0
        provider_lock = asyncio.Lock()
        first_error: List[BaseException] = []

        # Open one shared r+b handle protected by _file_lock so shutdown/cancel always closes cleanly on Windows
        fh = part.open("r+b")
        with self._file_lock:
            self._active_file = fh

        def _write_at(offset: int, data: bytes) -> None:
            with self._file_lock:
                if self._active_file is None:
                    raise asyncio.CancelledError()
                self._active_file.seek(offset)
                self._active_file.write(data)

        def _mark_segment_done(seg_idx: int) -> None:
            with self._file_lock:
                done_segments.add(seg_idx)
                self._save_meta(meta, digest, total, chunk_size, done_segments)
                seg_start = seg_idx * chunk_size
                self.partial_bytes = min(total, self.partial_bytes + (min(total, seg_start + chunk_size) - seg_start))
                self.can_resume = True

        async def _worker() -> None:
            nonlocal provider_idx
            self.active_connections += 1
            try:
                while not self._cancel_event.is_set():
                    try:
                        seg_idx = pending_queue.get_nowait()
                    except asyncio.QueueEmpty:
                        return

                    seg_start = seg_idx * chunk_size
                    seg_end = min(total, seg_start + chunk_size) - 1
                    seg_len = seg_end - seg_start + 1
                    max_attempts = max(1, self.prefs.max_retries + 1)

                    written_in_seg = 0
                    attempt = 0
                    succeeded = False

                    while attempt < max_attempts and not self._cancel_event.is_set():
                        async with provider_lock:
                            prov = providers[provider_idx % len(providers)]
                        self.active_provider_id = prov["id"]
                        self.active_provider_label = prov["label"]

                        req_start = seg_start + written_in_seg
                        headers = {"Range": f"bytes={req_start}-{seg_end}"}
                        try:
                            async with client.stream("GET", prov["url"], headers=headers) as res:
                                res.raise_for_status()
                                if res.status_code != 206:
                                    raise ValueError("Provider did not honor HTTP Range request")
                                async for chunk in res.aiter_bytes(self._read_chunk_size()):
                                    if self._cancel_event.is_set():
                                        raise asyncio.CancelledError()
                                    if not chunk:
                                        continue
                                    remaining = seg_len - written_in_seg
                                    if len(chunk) > remaining:
                                        chunk = chunk[:remaining]
                                    await limiter.acquire(len(chunk))
                                    await asyncio.to_thread(_write_at, seg_start + written_in_seg, chunk)
                                    written_in_seg += len(chunk)
                                    self._record_progress(len(chunk))
                                    if written_in_seg >= seg_len:
                                        break
                            if written_in_seg == seg_len:
                                await asyncio.to_thread(_mark_segment_done, seg_idx)
                                self.retry_attempt = 0
                                succeeded = True
                                break
                            raise httpx.ReadError("Short read before segment end")
                        except asyncio.CancelledError:
                            raise
                        except (httpx.HTTPError, OSError, ValueError) as exc:
                            attempt += 1
                            self.retry_attempt = attempt
                            if len(providers) > 1:
                                async with provider_lock:
                                    provider_idx = (provider_idx + 1) % len(providers)
                            if attempt >= max_attempts:
                                if not first_error:
                                    first_error.append(exc)
                                return
                            backoff = min(15.0, 1.5 * (2 ** (attempt - 1)))
                            # Sleep in small slices so cancel stays instant
                            slept = 0.0
                            while slept < backoff and not self._cancel_event.is_set():
                                await asyncio.sleep(min(0.25, backoff - slept))
                                slept += 0.25

                    if not succeeded:
                        return
            finally:
                self.active_connections = max(0, self.active_connections - 1)

        workers = [asyncio.create_task(_worker()) for _ in range(max_workers)]
        for w in workers:
            self._active_tasks.add(w)
            w.add_done_callback(self._active_tasks.discard)

        try:
            await asyncio.gather(*workers)
        except asyncio.CancelledError:
            for w in workers:
                if not w.done():
                    w.cancel()
            await asyncio.gather(*workers, return_exceptions=True)
            raise
        finally:
            with self._file_lock:
                if self._active_file is not None:
                    try:
                        self._active_file.flush()
                        self._active_file.close()
                    except OSError:
                        pass
                    self._active_file = None

        if self._cancel_event.is_set():
            raise asyncio.CancelledError()
        if first_error:
            raise first_error[0]

    async def _download_single_stream(
        self,
        client: httpx.AsyncClient,
        provider: Dict[str, str],
        part: Path,
        meta: Path,
        total: int,
        resume: bool,
    ) -> None:
        """Fallback single-stream downloader when Range requests are not supported."""
        meta.unlink(missing_ok=True)
        offset = 0
        if resume and part.is_file():
            sz = part.stat().st_size
            if 0 < sz < total:
                offset = sz
        self.received = offset
        self.active_provider_id = provider["id"]
        self.active_provider_label = provider["label"]
        self.active_connections = 1
        limiter = _BandwidthLimiter(lambda: self.prefs.speed_limit_kbps)

        try:
            headers = {"Range": f"bytes={offset}-"} if offset > 0 else {}
            async with client.stream("GET", provider["url"], headers=headers) as res:
                res.raise_for_status()
                if res.status_code != 206:
                    offset = 0
                    self.received = 0
                mode = "ab" if offset > 0 else "wb"
                with part.open(mode) as fh:
                    with self._file_lock:
                        self._active_file = fh
                    async for chunk in res.aiter_bytes(self._read_chunk_size()):
                        if self._cancel_event.is_set():
                            raise asyncio.CancelledError()
                        if self.received + len(chunk) > total:
                            raise ValueError("Model exceeds expected size")
                        await limiter.acquire(len(chunk))
                        await asyncio.to_thread(fh.write, chunk)
                        self._record_progress(len(chunk))
                        self.partial_bytes = self.received
                        self.can_resume = self.received > 0
                    fh.flush()
        finally:
            self.active_connections = 0
            with self._file_lock:
                self._active_file = None

    async def fetch(self, dest: Path, expected_digest: str, resume_override: Optional[bool] = None) -> None:
        part, meta = self._part_paths(dest)
        resume = self.prefs.auto_resume if resume_override is None else resume_override
        if not resume:
            self._discard_partial()

        providers = resolve_provider_chain(self.prefs.provider)
        self._speed_bps = 0.0
        self._speed_samples.clear()
        self.retry_attempt = 0
        self.state = "downloading"
        self.message = ""

        limits = httpx.Limits(
            max_connections=max(8, self.prefs.max_connections + 2),
            max_keepalive_connections=max(8, self.prefs.max_connections + 2),
        )
        timeout = httpx.Timeout(connect=20.0, read=45.0, write=30.0, pool=30.0)

        async with httpx.AsyncClient(follow_redirects=True, timeout=timeout, limits=limits) as client:
            # Probe first reachable provider to check Range capability
            usable: List[Dict[str, str]] = []
            supports_range = False
            for prov in providers:
                if self._cancel_event.is_set():
                    raise asyncio.CancelledError()
                ok, has_range = await self._probe_provider(client, prov["url"])
                if ok:
                    usable.append(prov)
                    supports_range = supports_range or has_range

            if not usable:
                # Even if probe failed transiently, let parallel worker retry with backoff
                usable = list(providers)
                supports_range = True

            if supports_range:
                await self._download_parallel_segments(
                    client, usable, part, meta, expected_digest, self.total, resume
                )
            else:
                await self._download_single_stream(
                    client, usable[0], part, meta, self.total, resume
                )

        if self._cancel_event.is_set():
            raise asyncio.CancelledError()

        # Verify downloaded file with streaming SHA-256 before ever touching `dest`
        self.state = "verifying"
        self._verify_done = 0
        self._verify_total = self.total

        def _on_hash_progress(done: int, tot: int) -> None:
            self._verify_done = done
            self._verify_total = tot

        ok = await asyncio.to_thread(
            verify_sha256, part, self.total, expected_digest, self._cancel_event, _on_hash_progress
        )
        if self._cancel_event.is_set():
            raise asyncio.CancelledError()
        if not ok:
            # Corrupted download: remove broken partial so next retry downloads cleanly
            self._discard_partial()
            raise ValueError("Downloaded file failed checksum verification (corrupted or incomplete).")

        # Atomic move into place: never overwrites a working model with an incomplete file
        part.replace(dest)
        meta.unlink(missing_ok=True)
        self.can_resume = False
        self.partial_bytes = 0

    async def install(self, resume: Optional[bool] = None) -> None:
        if self._install_lock.locked():
            return
        async with self._install_lock:
            if self.state == "ready":
                return
            self._cancel_event.clear()
            self.error = ""
            self.message = ""
            self.state = "verifying"
            try:
                manifest = self._manifest_rel()
                raw = (self.seed / manifest).read_bytes()
                image = json.loads(raw)
                weights, = [x for x in image["layers"] if x["mediaType"] == "application/vnd.ollama.image.model"]
                if weights["digest"] != f"sha256:{MODEL_SHA256}":
                    raise ValueError("Unexpected model manifest")
                self.total = int(weights["size"])
                blobs = self.cache / "blobs"
                blobs.mkdir(parents=True, exist_ok=True)
                target = self.cache / manifest
                target.parent.mkdir(parents=True, exist_ok=True)

                for layer in [image["config"], *image["layers"]]:
                    digest = layer["digest"].removeprefix("sha256:")
                    if len(digest) != 64 or any(c not in "0123456789abcdef" for c in digest):
                        raise ValueError("Invalid layer digest")
                    blob = blobs / ("sha256-" + digest)
                    if layer == weights:
                        self._verify_done = 0
                        self._verify_total = self.total
                        already_valid = await asyncio.to_thread(
                            verify_sha256,
                            blob,
                            self.total,
                            digest,
                            self._cancel_event,
                            lambda d, t: setattr(self, "_verify_done", d),
                        )
                        if self._cancel_event.is_set():
                            raise asyncio.CancelledError()
                        if not already_valid:
                            await self.fetch(blob, digest, resume_override=resume)
                    else:
                        data = (self.seed / "blobs" / blob.name).read_bytes()
                        if hashlib.sha256(data).hexdigest() != digest:
                            raise ValueError("Damaged metadata blob")
                        if not blob.exists() or blob.read_bytes() != data:
                            pending = blob.with_suffix(".tmp")
                            pending.write_bytes(data)
                            pending.replace(blob)

                # Manifest is written last, only after every blob is verified.
                if not target.exists() or target.read_bytes() != raw:
                    pending = target.with_suffix(".tmp")
                    pending.write_bytes(raw)
                    pending.replace(target)

                self.received = self.total
                self.model_installed = True
                self.can_resume = False
                self.partial_bytes = 0
                self.state = "ready"
            except asyncio.CancelledError:
                self.inspect_local_state()
                if not self.model_installed:
                    self.state = "cancelled"
                    self.error = CANCELLED_MSG
                    self.message = CANCELLED_MSG
            except httpx.HTTPError:
                self.inspect_local_state()
                self.error = "Download interrupted. Check your internet connection and click Retry Download."
                self.state = "failed"
            except OSError:
                self.inspect_local_state()
                self.error = "Check free disk space and folder permissions, then retry."
                self.state = "failed"
            except (ValueError, KeyError, TypeError) as exc:
                self.inspect_local_state()
                self.error = str(exc) or "Model verification failed. Click Retry Download."
                self.state = "failed"


def bundled_setup(model: str, endpoint: str) -> ModelSetup | None:
    if (
        model == BUNDLED_MODEL
        and endpoint == "http://127.0.0.1:11439"
        and os.getenv("RIKO_MODEL_SEED")
        and os.getenv("OLLAMA_MODELS")
    ):
        return ModelSetup(Path(os.environ["RIKO_MODEL_SEED"]), Path(os.environ["OLLAMA_MODELS"]))
    return None

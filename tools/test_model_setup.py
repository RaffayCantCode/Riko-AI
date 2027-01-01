"""Offline regression tests for the parallel resumable model downloader & verifier."""
import asyncio
import hashlib
import json
import struct
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

import httpx

from brain import download_config as dl_cfg
from brain import model_setup as setup
from brain import model_verify as verify


def _range_response(req: httpx.Request, payload: bytes) -> httpx.Response:
    rng = req.headers.get("Range")
    if rng and rng.startswith("bytes="):
        spec = rng.removeprefix("bytes=")
        start_s, end_s = spec.split("-", 1)
        start = int(start_s)
        end = int(end_s) if end_s else (len(payload) - 1)
        chunk = payload[start : end + 1]
        return httpx.Response(
            206,
            content=chunk,
            headers={"Content-Range": f"bytes {start}-{end}/{len(payload)}"},
        )
    return httpx.Response(200, content=payload)


class ModelInstallTests(unittest.IsolatedAsyncioTestCase):
    def setUp(self):
        work = tempfile.TemporaryDirectory()
        self.addCleanup(work.cleanup)
        self.work_dir = Path(work.name)
        seed, cache = self.work_dir / "seed", self.work_dir / "cache"
        self.prefs = dl_cfg.DownloadPrefs(
            provider="auto",
            speed_limit_kbps=0,
            max_connections=3,
            max_retries=1,
            auto_resume=True,
        )
        self.content = (b"GGUF" + b"0123456789abcdef" * 4096)  # ~64 KiB test payload
        self.digest = hashlib.sha256(self.content).hexdigest()
        pin = patch.object(setup, "MODEL_SHA256", self.digest)
        pin.start()
        self.addCleanup(pin.stop)
        pin2 = patch.object(verify, "MODEL_SHA256", self.digest)
        pin2.start()
        self.addCleanup(pin2.stop)
        # Small 16 KiB segments for fast multi-segment unit tests
        seg_patch = patch.object(setup, "SEGMENT_SIZE", 16 * 1024)
        seg_patch.start()
        self.addCleanup(seg_patch.stop)

        layer = dict(
            digest="sha256:" + self.digest,
            size=len(self.content),
            mediaType="application/vnd.ollama.image.model",
        )
        meta = b"metadata"
        meta_hash = hashlib.sha256(meta).hexdigest()
        (seed / "blobs").mkdir(parents=True)
        (seed / "blobs" / ("sha256-" + meta_hash)).write_bytes(meta)
        manifest = Path("manifests/registry.ollama.ai/library") / setup.BUNDLED_MODEL.replace(":", "/")
        (seed / manifest).parent.mkdir(parents=True)
        (seed / manifest).write_text(json.dumps({
            "config": {"digest": "sha256:" + meta_hash},
            "layers": [layer],
        }))
        self.seed = seed
        self.cache = cache
        self.tag = cache / manifest
        self.blob = cache / "blobs" / ("sha256-" + self.digest)
        self.partial = cache / (self.blob.name + ".part")
        self.meta = cache / (self.blob.name + ".part.json")
        self.installer = setup.ModelSetup(seed, cache, prefs=self.prefs)

    async def attempt(self, handler):
        client = httpx.AsyncClient(transport=httpx.MockTransport(handler))
        with patch.object(setup.httpx, "AsyncClient", return_value=client):
            await self.installer.install()

    async def test_parallel_range_download_and_offline_restart(self):
        range_calls = 0

        def handler(req: httpx.Request):
            nonlocal range_calls
            if req.headers.get("Range"):
                range_calls += 1
            return _range_response(req, self.content)

        await self.attempt(handler)
        self.assertEqual(self.installer.state, "ready")
        self.assertTrue(self.installer.model_installed)
        self.assertEqual(self.blob.read_bytes(), self.content)
        self.assertTrue(self.tag.exists())
        self.assertFalse(self.partial.exists())
        self.assertGreaterEqual(range_calls, 4)

        # Restarting offline detects already-verified model and skips download completely
        self.installer = setup.ModelSetup(self.seed, self.cache, prefs=self.prefs)
        self.assertTrue(self.installer.model_installed)
        await self.attempt(lambda req: self.fail("Unexpected redownload"))
        self.assertEqual(self.installer.state, "ready")

    async def test_resume_after_network_failure_preserves_segments(self):
        self.cache.mkdir(parents=True, exist_ok=True)
        # Pre-populate 1 completed 16 KiB segment
        buf = bytearray(len(self.content))
        buf[: 16 * 1024] = self.content[: 16 * 1024]
        self.partial.write_bytes(bytes(buf))
        self.meta.write_text(json.dumps({
            "sha256": self.digest,
            "total": len(self.content),
            "chunk_size": 16 * 1024,
            "done": [0],
        }))

        def offline(_req):
            raise httpx.ConnectError("Offline")

        await self.attempt(offline)
        self.assertEqual(self.installer.state, "failed")
        self.assertFalse(self.tag.exists())
        self.assertTrue(self.partial.exists())
        self.assertTrue(self.installer.can_resume)
        self.assertEqual(self.installer.partial_bytes, 16 * 1024)

        # Resuming skips segment 0 (bytes 0..16383) and only downloads remaining segments
        seen_ranges = []

        def resume(req: httpx.Request):
            r = req.headers.get("Range", "")
            if r != "bytes=0-0":
                seen_ranges.append(r)
            return _range_response(req, self.content)

        await self.attempt(resume)
        self.assertEqual(self.installer.state, "ready")
        self.assertEqual(self.blob.read_bytes(), self.content)
        self.assertFalse(any(r.startswith("bytes=0-") for r in seen_ranges))

    async def test_provider_failover_in_auto_mode(self):
        hosts_tried = []

        def failover(req: httpx.Request):
            hosts_tried.append(req.url.host)
            if "github.com" in req.url.host:
                raise httpx.ConnectError("GitHub unreachable")
            return _range_response(req, self.content)

        await self.attempt(failover)
        self.assertEqual(self.installer.state, "ready")
        self.assertEqual(self.blob.read_bytes(), self.content)
        self.assertIn("registry.ollama.ai", hosts_tried)

    async def test_damage_detected_and_retry_recovers(self):
        corrupt = b"x" * len(self.content)
        await self.attempt(lambda req: httpx.Response(200, content=corrupt))
        self.assertEqual(self.installer.state, "failed")
        self.assertFalse(self.blob.exists())
        self.assertFalse(self.tag.exists())
        self.assertFalse(self.partial.exists())

        await self.attempt(lambda req: _range_response(req, self.content))
        self.assertEqual(self.installer.state, "ready")
        self.assertEqual(self.blob.read_bytes(), self.content)
        self.assertTrue(self.tag.exists())

    async def test_cancel_preserves_partial_and_sets_cancelled_state(self):
        self.cache.mkdir(parents=True, exist_ok=True)
        buf = bytearray(len(self.content))
        buf[: 16 * 1024] = self.content[: 16 * 1024]
        self.partial.write_bytes(bytes(buf))
        self.meta.write_text(json.dumps({
            "sha256": self.digest,
            "total": len(self.content),
            "chunk_size": 16 * 1024,
            "done": [0],
        }))
        snap = self.installer.cancel(preserve_partial=True)
        self.assertEqual(snap["state"], "cancelled")
        self.assertEqual(snap["error"], setup.CANCELLED_MSG)
        self.assertTrue(self.partial.exists())
        self.assertTrue(snap["can_resume"])
        self.assertEqual(snap["partial_bytes"], 16 * 1024)

    def test_download_prefs_persistence_and_clamping(self):
        pref_file = self.work_dir / "download_prefs.json"
        saved = dl_cfg.save_download_prefs(
            dl_cfg.DownloadPrefs.from_dict({
                "provider": "ollama_registry",
                "speed_limit_kbps": 2048,
                "max_connections": 99,  # clamped to 8
                "max_retries": 3,
                "auto_resume": False,
                "download_optional_updates": True,
            }),
            path=pref_file,
        )
        loaded = dl_cfg.load_download_prefs(path=pref_file)
        self.assertEqual(loaded.provider, "ollama_registry")
        self.assertEqual(loaded.speed_limit_kbps, 2048)
        self.assertEqual(loaded.max_connections, 8)
        self.assertEqual(loaded.max_retries, 3)
        self.assertFalse(loaded.auto_resume)
        self.assertTrue(loaded.download_optional_updates)
        self.assertEqual(saved, loaded)

    def test_manual_gguf_validation_and_import(self):
        bad_file = self.work_dir / "fake.txt"
        bad_file.write_bytes(b"not a gguf")
        ok, msg, _ = verify.validate_gguf_file(bad_file, min_size_bytes=32)
        self.assertFalse(ok)
        self.assertIn(".gguf", msg)

        bad_gguf = self.work_dir / "broken.gguf"
        bad_gguf.write_bytes(b"NOPE" + b"\x00" * 64)
        ok, msg, _ = verify.validate_gguf_file(bad_gguf, min_size_bytes=32)
        self.assertFalse(ok)
        self.assertIn("GGUF", msg)

        good_gguf = self.work_dir / "custom_test.gguf"
        header = b"GGUF" + struct.pack("<IQQ", 3, 128, 24)
        good_gguf.write_bytes(header + b"\x01" * 1024)
        ok, _msg, info = verify.validate_gguf_file(good_gguf, min_size_bytes=32)
        self.assertTrue(ok)
        self.assertEqual(info["gguf_version"], 3)

        ok, msg, tag = verify.import_manual_gguf(good_gguf, self.cache, self.seed, min_size_bytes=32)
        self.assertTrue(ok)
        self.assertEqual(tag, "riko-custom:latest")
        self.assertTrue((self.cache / "manifests/registry.ollama.ai/library/riko-custom/latest").is_file())

    async def test_bandwidth_limiter_actually_throttles(self):
        import time as _time
        limit_state = {"kbps": 128}  # 128 KB/s
        limiter = setup._BandwidthLimiter(lambda: limit_state["kbps"])
        t0 = _time.monotonic()
        # Acquire 96 KiB -> at 128 KiB/s with small initial burst, must take at least ~0.45s
        for _ in range(6):
            await limiter.acquire(16 * 1024)
        elapsed = _time.monotonic() - t0
        self.assertGreaterEqual(elapsed, 0.45)

        # Switching to unlimited (0) should return immediately
        limit_state["kbps"] = 0
        t1 = _time.monotonic()
        await limiter.acquire(256 * 1024)
        self.assertLess(_time.monotonic() - t1, 0.1)

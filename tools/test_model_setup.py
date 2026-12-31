"""Offline regression tests for the first-launch model cache."""
import hashlib
import json
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

import httpx

from brain import model_setup as setup


class ModelInstallTests(unittest.IsolatedAsyncioTestCase):
    def setUp(self):
        work = tempfile.TemporaryDirectory()
        self.addCleanup(work.cleanup)
        seed, cache = Path(work.name) / "seed", Path(work.name) / "cache"
        self.installer = setup.ModelSetup(seed, cache)
        self.content = b"first half and second half"
        digest = hashlib.sha256(self.content).hexdigest()
        pin = patch.object(setup, "MODEL_SHA256", digest)
        pin.start()
        self.addCleanup(pin.stop)
        layer = dict(digest="sha256:" + digest, size=len(self.content),
                     mediaType="application/vnd.ollama.image.model")
        meta = b"metadata"
        meta_hash = hashlib.sha256(meta).hexdigest()
        (seed / "blobs").mkdir(parents=True)
        (seed / "blobs" / ("sha256-" + meta_hash)).write_bytes(meta)
        manifest = Path("manifests/registry.ollama.ai/library") / setup.BUNDLED_MODEL.replace(":", "/")
        (seed / manifest).parent.mkdir(parents=True)
        (seed / manifest).write_text(json.dumps({
            "config": {"digest": "sha256:" + meta_hash}, "layers": [layer]
        }))
        self.tag = cache / manifest
        self.blob = cache / "blobs" / ("sha256-" + digest)
        self.partial = cache / (self.blob.name + ".part")

    async def attempt(self, handler):
        client = httpx.AsyncClient(transport=httpx.MockTransport(handler))
        with patch.object(setup.httpx, "AsyncClient", return_value=client):
            await self.installer.install()

    async def test_first_run_then_offline_restart(self):
        await self.attempt(lambda req: httpx.Response(200, content=self.content))
        self.assertEqual(self.installer.state, "ready")
        self.assertEqual(self.blob.read_bytes(), self.content)
        self.installer = setup.ModelSetup(self.installer.seed, self.installer.cache)
        await self.attempt(lambda req: self.fail("Unexpected redownload"))
        self.assertEqual(self.installer.state, "ready")

    async def test_resume_after_network_failure(self):
        self.partial.parent.mkdir()
        self.partial.write_bytes(self.content[:5])

        def offline(req):
            raise httpx.ConnectError("Offline")

        await self.attempt(offline)
        self.assertEqual(self.installer.state, "error")
        self.assertFalse(self.tag.exists())

        def resume(req):
            self.assertEqual(req.headers["Range"], "bytes=5-")
            return httpx.Response(206, content=self.content[5:],
                                  headers={"Content-Range": f"bytes 5-{len(self.content)-1}/{len(self.content)}"})

        await self.attempt(resume)
        self.assertEqual(self.blob.read_bytes(), self.content)
        self.assertTrue(self.tag.exists())

    async def test_damage_then_retry_with_full_response(self):
        await self.attempt(lambda req: httpx.Response(200, content=b"x" * len(self.content)))
        self.assertFalse(self.blob.exists())
        self.assertFalse(self.tag.exists())
        self.assertFalse(self.partial.exists())
        self.partial.write_bytes(b"partial")
        await self.attempt(lambda req: httpx.Response(200, content=self.content))
        self.assertEqual(self.blob.read_bytes(), self.content)
        self.assertTrue(self.tag.exists())

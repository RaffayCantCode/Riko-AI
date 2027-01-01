"""Offline tests for title discovery, instant room entry + bg warmup, cancel/retry, and readiness gate."""
import os
import unittest
from unittest.mock import AsyncMock, Mock, patch

from brain.download_config import DownloadPrefs
from brain.launcher import SetupManager
from brain.model_setup import CANCELLED_MSG
from brain.version import BUNDLED_MODEL


class LauncherTests(unittest.IsolatedAsyncioTestCase):
    def setUp(self):
        self.store = Mock()
        self.store.get_state.return_value = None
        self.store.stats.return_value = {"conversations": 0}
        self.llm = Mock(model_name=BUNDLED_MODEL, base_url="http://127.0.0.1:11439")
        self.llm.check_health = AsyncMock(return_value=(True, [BUNDLED_MODEL]))
        self.llm.warmup = AsyncMock()
        self.updater = Mock(check_and_stage=AsyncMock())
        self.prefs = DownloadPrefs(download_optional_updates=False)
        self.manager = SetupManager(self.llm, None, self.store, self.updater, prefs=self.prefs)

    async def test_title_offline_then_double_play_with_bg_warmup(self):
        with patch.dict(os.environ, {"RIKO_LAUNCHER": "1", "RIKO_CHECK_UPDATES": "0"}), patch(
            "brain.launcher.personal_models", AsyncMock(return_value=[])
        ):
            self.manager.boot()
            await self.manager.check
        self.updater.check_and_stage.assert_not_awaited()
        self.assertFalse(self.manager.profile()["saved"])
        self.manager.start()
        self.manager.start()
        await self.manager.task
        self.assertEqual(self.manager.state, "ready")
        if self.manager._warmup_task:
            await self.manager._warmup_task
        self.llm.warmup.assert_awaited_once()

    async def test_existing_room_and_failed_ollama_then_repair(self):
        self.store.get_state.side_effect = lambda key: {"needs": {"energy": 70}}.get(key)
        manager = SetupManager(self.llm, None, self.store, self.updater, prefs=self.prefs)
        self.assertTrue(manager.profile()["saved"])
        self.llm.check_health.side_effect = [(True, []), (True, [BUNDLED_MODEL])]
        manager.start()
        await manager.task
        self.assertEqual(manager.snapshot()["state"], "error")
        manager.start()
        await manager.task
        self.assertEqual(manager.state, "ready")
        self.store.set_state.assert_not_called()

    async def test_missing_personal_model_blocks_room(self):
        self.llm.model_name = "my-model:latest"
        self.manager.start()
        await self.manager.task
        self.assertEqual(self.manager.state, "error")
        self.assertFalse(self.manager.model_installed)
        self.llm.warmup.assert_not_awaited()

    async def test_cancel_sets_cancelled_message_and_allows_retry(self):
        snap = self.manager.cancel()
        self.assertEqual(snap["state"], "cancelled")
        self.assertEqual(snap["error"], CANCELLED_MSG)

        self.manager.retry()
        await self.manager.task
        self.assertEqual(self.manager.state, "ready")
        self.assertTrue(self.manager.model_installed)

    async def test_legacy_v1_save_transitions_to_resume_and_auto_downloads_updates(self):
        # Simulate a v1.0/v1.1 install (had conversations in memory.db, no launcher room_saved flag)
        self.store.get_state.return_value = None
        self.store.stats.return_value = {"conversations": 12}
        manager = SetupManager(self.llm, None, self.store, self.updater, prefs=DownloadPrefs())
        self.assertTrue(manager.profile()["saved"])
        with patch.dict(os.environ, {"RIKO_LAUNCHER": "1", "RIKO_CHECK_UPDATES": "1"}), patch(
            "brain.launcher.personal_models", AsyncMock(return_value=[])
        ):
            manager.boot()
            await manager.check
        self.updater.check_and_stage.assert_awaited_once_with(auto_download=True)

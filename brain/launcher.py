"""Lifecycle, model setup orchestration, manual model import, and offline readiness checks."""

import asyncio
from contextlib import suppress
import json
import os
from pathlib import Path
from typing import Any, Dict, List, Optional

import httpx

from brain.config import config
from brain.download_config import (
    DownloadPrefs,
    available_providers_info,
    load_download_prefs,
    save_download_prefs,
)
from brain.model_setup import CANCELLED_MSG
from brain.model_verify import import_manual_gguf
from brain.user_paths import USER_CONFIG_PATH, load_user_config
from brain.version import BUNDLED_MODEL


async def personal_models() -> List[str]:
    """Only enumerate a local Ollama instance; never pull a personal tag."""
    try:
        async with httpx.AsyncClient(timeout=1.5, trust_env=False) as client:
            r = await client.get("http://127.0.0.1:11434/api/tags")
            r.raise_for_status()
            return [m["name"] for m in r.json()["models"] if m.get("name")]
    except (httpx.HTTPError, ValueError, KeyError, TypeError):
        return []


class SetupManager:
    def __init__(self, llm, installer, store, updater, prefs: Optional[DownloadPrefs] = None):
        self.llm, self.installer = llm, installer
        self.store, self.updater = store, updater
        self.prefs = (installer.prefs if installer else None) or prefs or load_download_prefs()
        if self.installer:
            self.installer.prefs = self.prefs

        self.task: Optional[asyncio.Task] = None
        self.check: Optional[asyncio.Task] = None
        self._warmup_task: Optional[asyncio.Task] = None
        self._warmed_up: bool = False
        self.state = "waiting"
        self.error = ""
        self.message = ""
        self.personal: List[str] = []
        self.received = 0
        self.total = 0
        self.model_installed = bool(installer.model_installed) if installer else False
        self.has_save = bool(
            store.get_state("room_saved")
            or store.get_state("needs")
            or store.stats()["conversations"]
        )
        self._user_cancelled = False

    def boot(self) -> None:
        self.check = asyncio.create_task(self.discover())
        if not os.getenv("RIKO_LAUNCHER"):
            self.start()

    async def discover(self) -> None:
        self.personal = await personal_models()
        if self.installer:
            self.installer.inspect_local_state()
            self.model_installed = self.installer.model_installed
            # On first launch with no valid model installed yet, automatically fetch the model
            # from the configured provider (unless already running or explicitly cancelled).
            if (
                not self.model_installed
                and not self._user_cancelled
                and not (self.task and not self.task.done())
                and os.getenv("RIKO_AUTO_FETCH", "1") == "1"
            ):
                self.start()
        else:
            # Source checkout or external Ollama: check whether the configured model is already installed
            online, tags = await self.llm.check_health()
            if online:
                tag = self.llm.model_name.casefold()
                self.model_installed = bool({tag, tag + ":latest"}.intersection(t.casefold() for t in tags))

        if os.getenv("RIKO_CHECK_UPDATES", "1") == "1":
            await self.updater.check_and_stage(auto_download=True)

        # If model is already installed, quietly pre-warm Ollama in the background while on the title screen!
        if self.model_installed and os.getenv("RIKO_LAUNCHER") == "1":
            self._schedule_bg_warmup()

    def _schedule_bg_warmup(self) -> None:
        if self._warmed_up or (self._warmup_task and not self._warmup_task.done()):
            return
        async def _warm() -> None:
            try:
                online, tags = await self.llm.check_health()
                tag = self.llm.model_name.casefold()
                if online and {tag, tag + ":latest"}.intersection(t.casefold() for t in tags):
                    await self.llm.warmup()
                    self._warmed_up = True
            except Exception:
                pass
        self._warmup_task = asyncio.create_task(_warm())

    async def pull_default(self) -> None:
        # Source checkout path: pulls default model via local Ollama API (supports cancel cleanly).
        self.state = "downloading"
        self.total = self.received = 0
        async with httpx.AsyncClient(timeout=120.0, trust_env=False) as client:
            async with client.stream(
                "POST",
                self.llm.base_url + "/api/pull",
                json={"model": BUNDLED_MODEL, "stream": True},
            ) as response:
                response.raise_for_status()
                async for line in response.aiter_lines():
                    if not line:
                        continue
                    item = json.loads(line)
                    if item.get("error"):
                        raise RuntimeError("Ollama download failed. Check the connection and retry.")
                    if item.get("total", 0) >= self.total:
                        self.total = int(item.get("total", 0))
                        self.received = int(item.get("completed", 0))
        self.state = "checking"

    def profile(self) -> Dict[str, Any]:
        can_resume = bool(self.installer.can_resume) if self.installer else False
        partial_bytes = int(self.installer.partial_bytes) if self.installer else 0
        return {
            "saved": self.has_save,
            "models": self.personal,
            "default": BUNDLED_MODEL,
            "model_installed": self.model_installed,
            "can_resume": can_resume,
            "partial_bytes": partial_bytes,
            "download_prefs": self.prefs.to_dict(),
            "providers": available_providers_info(),
        }

    def snapshot(self) -> Dict[str, Any]:
        if self.installer and self.state in ("installing", "cancelled"):
            snap = self.installer.snapshot()
            if self.state == "cancelled":
                snap["state"] = "cancelled"
                snap["error"] = CANCELLED_MSG
                snap["message"] = CANCELLED_MSG
            return snap

        inst_snap = self.installer.snapshot() if self.installer else {}
        pct = 100.0 if self.state == "ready" else (
            round(min(99.9, 100.0 * self.received / self.total), 1) if self.total > 0 else 0.0
        )
        return {
            "state": self.state,
            "error": self.error,
            "message": self.message or self.error,
            "received": self.received if self.total > 0 else inst_snap.get("received", 0),
            "total": self.total if self.total > 0 else inst_snap.get("total", 0),
            "percent": pct,
            "speed_bps": 0,
            "eta_seconds": -1,
            "provider": self.prefs.provider,
            "provider_label": inst_snap.get("provider_label", ""),
            "active_connections": 0,
            "retry_attempt": 0,
            "can_resume": bool(inst_snap.get("can_resume", False)),
            "partial_bytes": int(inst_snap.get("partial_bytes", 0)),
            "model_installed": self.model_installed,
        }

    def start(self, resume: Optional[bool] = None) -> Dict[str, Any]:
        """Start or resume model setup + warmup. Prevents duplicate concurrent downloads."""
        if self.task and not self.task.done():
            return self.snapshot()
        self._user_cancelled = False
        self.error = ""
        self.message = ""
        self.state = "checking"
        self.task = asyncio.create_task(self.prepare(resume=resume))
        return self.snapshot()

    def retry(self, resume: Optional[bool] = None) -> Dict[str, Any]:
        """Retry/resume after cancellation or failure."""
        effective_resume = self.prefs.auto_resume if resume is None else resume
        return self.start(resume=effective_resume)

    def cancel(self) -> Dict[str, Any]:
        """Immediately cancel any active download safely while preserving partial progress."""
        self._user_cancelled = True
        if self.installer and self.installer.state != "ready":
            self.installer.cancel(preserve_partial=True)
        if self.task and not self.task.done():
            self.task.cancel()
        if not self.model_installed:
            self.state = "cancelled"
            self.error = CANCELLED_MSG
            self.message = CANCELLED_MSG
        return self.snapshot()

    def update_download_settings(self, updates: Dict[str, Any]) -> Dict[str, Any]:
        """Persist download preferences and apply live settings (e.g. speed limit, provider)."""
        merged = self.prefs.to_dict()
        merged.update(updates)
        self.prefs = save_download_prefs(DownloadPrefs.from_dict(merged))
        if self.installer:
            self.installer.prefs = self.prefs
        return {
            "prefs": self.prefs.to_dict(),
            "providers": available_providers_info(),
        }

    async def select_manual_model(self, file_path: str) -> Dict[str, Any]:
        """Validate and safely install a user-selected local .gguf file."""
        if self.task and not self.task.done():
            self.cancel()
            with suppress(asyncio.CancelledError):
                await self.task

        src = Path(file_path.strip().strip('"'))
        cache = self.installer.cache if self.installer else Path(
            os.getenv("OLLAMA_MODELS") or (Path.home() / ".ollama" / "models")
        )
        seed = self.installer.seed if self.installer else (
            Path(os.environ["RIKO_MODEL_SEED"]) if os.getenv("RIKO_MODEL_SEED") else None
        )

        self.state = "verifying"
        self.error = ""
        self.message = f"Validating {src.name}..."
        ok, msg, model_tag = await asyncio.to_thread(import_manual_gguf, src, cache, seed)
        if not ok:
            self.state = "cancelled" if self._user_cancelled else "not_installed"
            self.error = msg
            self.message = msg
            return {"ok": False, "message": msg, "setup": self.snapshot()}

        # Persist custom model choice without losing existing profile data
        self.update_download_settings({"custom_model_path": str(src)})
        self.llm.model_name = model_tag
        config.model_name = model_tag
        if model_tag != BUNDLED_MODEL:
            try:
                user_cfg = load_user_config()
                user_cfg["model"] = model_tag
                USER_CONFIG_PATH.write_text(json.dumps(user_cfg, indent=2) + "\n", encoding="utf-8")
            except OSError:
                pass
        if self.installer:
            self.installer.inspect_local_state()
            if model_tag == BUNDLED_MODEL:
                self.installer.state = "ready"
                self.installer.model_installed = True
        self.model_installed = True
        self._user_cancelled = False
        self.error = ""
        self.message = msg

        # Warm up the newly imported model so it's immediately ready for the room
        self.state = "loading"
        try:
            online = False
            for _ in range(10):
                online, _tags = await self.llm.check_health()
                if online:
                    break
                await asyncio.sleep(0.4)
            if online:
                await self.llm.warmup()
            self.state = "ready"
            return {"ok": True, "message": msg, "model": model_tag, "setup": self.snapshot()}
        except Exception as exc:
            self.state = "error"
            self.error = f"Model imported, but Ollama couldn't load it: {exc}"
            return {"ok": False, "message": self.error, "setup": self.snapshot()}

    async def prepare(self, resume: Optional[bool] = None) -> None:
        try:
            if self.installer and self.installer.state != "ready":
                self.state = "installing"
                await self.installer.install(resume=resume)
                if self.installer.state == "cancelled" or self._user_cancelled:
                    self.state = "cancelled"
                    self.error = CANCELLED_MSG
                    self.message = CANCELLED_MSG
                    return
                if self.installer.state != "ready":
                    self.error = self.installer.error
                    self.message = self.installer.error
                    self.state = "failed"
                    return
                self.model_installed = True

            self.state = "connecting"
            online = False
            tags: List[str] = []
            for _ in range(14):
                online, tags = await self.llm.check_health()
                if online:
                    break
                await asyncio.sleep(0.5)
            if not online:
                raise RuntimeError("Start Ollama or restore the runtime folder from the ZIP.")

            tag = self.llm.model_name.casefold()
            if (
                not self.installer
                and self.llm.model_name == BUNDLED_MODEL
                and self.llm.base_url in {"http://127.0.0.1:11434", "http://localhost:11434"}
                and tag not in {t.casefold() for t in tags}
                and not os.getenv("RIKO_MODEL", "").startswith("local:")
            ):
                await self.pull_default()
                online, tags = await self.llm.check_health()

            if not {tag, tag + ":latest"}.intersection(t.casefold() for t in tags):
                self.model_installed = False
                raise RuntimeError("Model missing. Choose Select Model, Retry Download, or pick an installed Ollama model in Settings.")

            self.model_installed = True
            # Open the room immediately instead of making the user stare at a loading bar!
            # Model warmup runs quietly in the background while Riko is already alive in his room.
            self.state = "ready"
            self._schedule_bg_warmup()
        except asyncio.CancelledError:
            if not self.model_installed:
                self.state = "cancelled"
                self.error = CANCELLED_MSG
                self.message = CANCELLED_MSG
        except httpx.HTTPStatusError as exc:
            self.error = f"Ollama returned {exc.response.status_code}. Check the model and retry."
            self.state = "error"
        except RuntimeError as exc:
            self.error = str(exc)
            self.state = "error"
        except (OSError, httpx.HTTPError, ValueError, TypeError, KeyError):
            self.error = "Could not load the model. Check free RAM and Ollama, then retry."
            self.state = "error"

    async def close(self) -> None:
        for task in (self.task, self.check, self._warmup_task):
            if task and not task.done():
                task.cancel()
                with suppress(asyncio.CancelledError):
                    await task
        if self.installer and self.installer.state != "ready":
            self.installer.cleanup_incomplete()

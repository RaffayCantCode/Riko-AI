"""Swappable local LLM adapter layer (Ollama implementation)."""

from abc import ABC, abstractmethod
from typing import Any, Dict, List, Optional, Tuple
import httpx


class LLMAdapter(ABC):
    @abstractmethod
    async def check_health(self) -> Tuple[bool, List[str]]:
        """Returns (is_connected, available_model_names)."""

    @abstractmethod
    async def warmup(self) -> None:
        """Pre-loads the active model into GPU VRAM quietly on server start."""
        try:
            active_model = await self.resolve_model()
            await self._client.post(
                f"{self.base_url}/api/chat",
                json={
                    "model": active_model,
                    "messages": [],
                    "keep_alive": "30m",
                    "options": {"num_ctx": 2048},
                },
                timeout=60.0,
            )
        except Exception:
            pass

    async def chat(self, messages: List[Dict[str, str]], options: Optional[Dict[str, Any]] = None) -> str:
        """Generates a freeform reply from chat messages."""


class OllamaAdapter(LLMAdapter):
    def __init__(self, base_url: str, model_name: str, timeout: float = 60.0) -> None:
        self.base_url = base_url.rstrip("/")
        self.model_name = model_name
        self.timeout = timeout
        # Persistent client reuses localhost TCP sockets for lower latency
        self._client = httpx.AsyncClient(timeout=timeout)

    async def check_health(self) -> Tuple[bool, List[str]]:
        try:
            resp = await self._client.get(f"{self.base_url}/api/tags", timeout=3.0)
            resp.raise_for_status()
            data = resp.json()
            models = [m.get("name", "") for m in data.get("models", []) if m.get("name")]
            return True, models
        except Exception:
            return False, []

    async def resolve_model(self) -> str:
        """Uses configured model if installed, otherwise falls back to first available local model."""
        ok, models = await self.check_health()
        if not ok or not models:
            return self.model_name
        if self.model_name in models:
            return self.model_name
        base = self.model_name.split(":")[0]
        for m in models:
            if m.startswith(base):
                return m
        return models[0]

    async def warmup(self) -> None:
        """Pre-loads the active model into GPU VRAM quietly on server start."""
        try:
            active_model = await self.resolve_model()
            await self._client.post(
                f"{self.base_url}/api/chat",
                json={
                    "model": active_model,
                    "messages": [],
                    "keep_alive": "30m",
                    "options": {"num_ctx": 2048},
                },
                timeout=60.0,
            )
        except Exception:
            pass

    async def chat(self, messages: List[Dict[str, str]], options: Optional[Dict[str, Any]] = None) -> str:
        active_model = await self.resolve_model()
        default_opts: Dict[str, Any] = {
            "temperature": 0.92,
            "top_p": 0.92,
            "repeat_penalty": 1.15,
            "num_predict": 90,
            "num_ctx": 2048,
            "stop": ["\n\n"],
        }
        if options:
            default_opts.update(options)

        payload: Dict[str, Any] = {
            "model": active_model,
            "messages": messages,
            "stream": False,
            "keep_alive": "30m",
            "options": default_opts,
        }
        resp = await self._client.post(f"{self.base_url}/api/chat", json=payload)
        resp.raise_for_status()
        data = resp.json()
        return data.get("message", {}).get("content", "").strip()

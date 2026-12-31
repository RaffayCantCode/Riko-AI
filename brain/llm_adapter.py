"""Swappable local LLM adapter layer (Ollama implementation)."""

from abc import ABC, abstractmethod
from typing import Any, Dict, List, Optional, Tuple
import httpx
from brain.version import BUNDLED_MODEL


class LLMAdapter(ABC):
    @abstractmethod
    async def check_health(self) -> Tuple[bool, List[str]]:
        """Returns (is_connected, available_model_names)."""

    @abstractmethod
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
        """Let Ollama resolve exact tags and implicit :latest without picking unrelated weights."""
        return self.model_name

    async def chat(self, messages: List[Dict[str, str]], options: Optional[Dict[str, Any]] = None) -> str:
        active_model = await self.resolve_model()
        default_opts: Dict[str, Any] = {
            "temperature": 0.68,
            "top_p": 0.90,
            "repeat_penalty": 1.12,
            "num_predict": 115,
            "stop": ["\n\n"],
            "num_ctx": 2048 if active_model == BUNDLED_MODEL else 4096,
            "num_batch": 64,
            "num_gpu": 0,
        }
        if options:
            default_opts.update(options)

        payload: Dict[str, Any] = {
            "model": active_model,
            "messages": messages,
            "stream": False,
            "keep_alive": "30s",
            "options": default_opts,
        }
        if active_model.startswith("qwen3:"):
            payload["think"] = False
        resp = await self._client.post(f"{self.base_url}/api/chat", json=payload)
        resp.raise_for_status()
        data = resp.json()
        return data.get("message", {}).get("content", "").strip()

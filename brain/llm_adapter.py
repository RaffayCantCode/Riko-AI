"""Swappable local LLM adapter layer (Ollama implementation)."""

from abc import ABC, abstractmethod
from typing import Any, Dict, List, Optional, Tuple
import httpx


class LLMAdapter(ABC):
    @abstractmethod
    async def check_health(self) -> Tuple[bool, List[str]]:
        """Returns (is_connected, available_model_names)."""

    @abstractmethod
    async def chat(self, messages: List[Dict[str, str]], options: Optional[Dict[str, Any]] = None) -> str:
        """Generates a freeform reply from chat messages."""


class OllamaAdapter(LLMAdapter):
    def __init__(self, base_url: str, model_name: str, timeout: float = 90.0) -> None:
        self.base_url = base_url.rstrip("/")
        self.model_name = model_name
        self.timeout = timeout
        # Skip OS proxy lookup and reuse keep-alive sockets for lowest reply latency on Windows
        self._client = httpx.AsyncClient(
            timeout=timeout,
            trust_env=False,
            limits=httpx.Limits(max_keepalive_connections=4, max_connections=8),
        )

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
        """Uses configured model directly (keeps explicit tags clean)."""
        return self.model_name

    async def warmup(self) -> None:
        """Check actual CPU/Vulkan load success before allowing the room to open."""
        response = await self._client.post(
            f"{self.base_url}/api/chat",
            json={"model": self.model_name, "messages": [], "stream": False,
                  "keep_alive": "5m", "options": {"num_ctx": 3072}},
            timeout=90.0,
        )
        response.raise_for_status()
        if response.json().get("error"):
            raise RuntimeError("Ollama could not load this model. Check RAM or select another model.")

    async def chat(self, messages: List[Dict[str, str]], options: Optional[Dict[str, Any]] = None) -> str:
        active_model = await self.resolve_model()
        default_opts: Dict[str, Any] = {
            "temperature": 0.68,
            "top_p": 0.88,
            "repeat_penalty": 1.12,
            "num_predict": 120,
            "num_ctx": 3072,
        }
        if options:
            default_opts.update(options)

        payload: Dict[str, Any] = {
            "model": active_model,
            "messages": messages,
            "stream": False,
            "keep_alive": "5m",
            "options": default_opts,
        }
        if active_model.startswith("qwen3:"):
            payload["think"] = False
        resp = await self._client.post(f"{self.base_url}/api/chat", json=payload)
        resp.raise_for_status()
        data = resp.json()
        return data.get("message", {}).get("content", "").strip()

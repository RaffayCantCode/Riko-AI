"""Configuration for Riko's decoupled local AI brain.

Reads user customization from Documents/Riko AI/config.json (with optional
environment variable overrides for advanced users).
"""

import os
from dataclasses import dataclass
from brain.user_paths import load_user_config
from brain.version import BUNDLED_MODEL


@dataclass
class BrainConfig:
    ollama_url: str
    model_name: str
    vision_model: str
    host: str
    port: int
    max_history_turns: int
    companion_name: str
    personality_note: str


def _build_config() -> BrainConfig:
    user_cfg = load_user_config()
    endpoint = str(user_cfg["ollama_url"])
    model = os.getenv("RIKO_MODEL", str(user_cfg["model"])).strip()
    # Explicit personal tags also distinguish a deliberate 3B choice from the legacy default.
    personal = model.startswith("local:")
    if personal:
        model = model.removeprefix("local:").strip()

    # Older profiles saved the original model tag even when users never chose a model.
    default_url = "http://127.0.0.1:11434"
    bundled = bool(os.getenv("RIKO_BUNDLED"))
    old_profile = (
        bundled
        and not personal
        and model == "llama3.2:3b"
        and endpoint == default_url
        and "RIKO_MODEL" not in os.environ
        and "RIKO_OLLAMA_URL" not in os.environ
    )
    if (model == "bundled" and not personal) or old_profile:
        model = BUNDLED_MODEL
        if bundled and endpoint == default_url:
            endpoint = "http://127.0.0.1:11439"
    return BrainConfig(
        ollama_url=os.getenv("RIKO_OLLAMA_URL", endpoint),
        model_name=model,
        vision_model=os.getenv("RIKO_VISION_MODEL", str(user_cfg.get("vision_model", ""))).strip(),
        host=os.getenv("RIKO_BRAIN_HOST", "127.0.0.1"),
        port=int(os.getenv("RIKO_BRAIN_PORT", "8765")),
        max_history_turns=int(user_cfg.get("max_history_turns", 12)),
        companion_name=str(user_cfg.get("companion_name", "Riko")).strip() or "Riko",
        personality_note=str(user_cfg.get("personality_note", "")).strip(),
    )


config = _build_config()

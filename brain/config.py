"""Configuration for Riko's decoupled local AI brain.

Reads user customization from Documents/Riko AI/config.json (with optional
environment variable overrides for advanced users).
"""

import os
from dataclasses import dataclass
from brain.user_paths import load_user_config


@dataclass
class BrainConfig:
    ollama_url: str
    model_name: str
    host: str
    port: int
    max_history_turns: int
    companion_name: str
    personality_note: str


def _build_config() -> BrainConfig:
    user_cfg = load_user_config()
    return BrainConfig(
        ollama_url=os.getenv("RIKO_OLLAMA_URL", str(user_cfg.get("ollama_url", "http://127.0.0.1:11434"))),
        model_name=os.getenv("RIKO_MODEL", str(user_cfg.get("model", "llama3.2:3b"))),
        host=os.getenv("RIKO_BRAIN_HOST", "127.0.0.1"),
        port=int(os.getenv("RIKO_BRAIN_PORT", "8765")),
        max_history_turns=int(user_cfg.get("max_history_turns", 12)),
        companion_name=str(user_cfg.get("companion_name", "Riko")).strip() or "Riko",
        personality_note=str(user_cfg.get("personality_note", "")).strip(),
    )


config = _build_config()

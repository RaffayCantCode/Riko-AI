"""Download provider configuration and persistent user download preferences."""

from dataclasses import asdict, dataclass
import json
from pathlib import Path
from typing import Any, Dict, List

from brain.user_paths import USER_ROOT, ensure_user_dirs
from brain.version import GITHUB_REPO, MODEL_SHA256

MODEL_ASSET = "Riko-Llama-3.2-3B.gguf"

# Genuinely verified, live download providers serving the exact same SHA-256 GGUF blob
# (both verified to support HTTP 206 Partial Content Range requests).
PROVIDERS: Dict[str, Dict[str, str]] = {
    "auto": {
        "id": "auto",
        "label": "Auto (GitHub -> Ollama)",
        "url": "",
    },
    "github": {
        "id": "github",
        "label": "GitHub Releases",
        "url": f"https://github.com/{GITHUB_REPO}/releases/download/v1.0.0/{MODEL_ASSET}",
    },
    "ollama_registry": {
        "id": "ollama_registry",
        "label": "Ollama Registry",
        "url": f"https://registry.ollama.ai/v2/library/llama3.2/blobs/sha256:{MODEL_SHA256}",
    },
}

VALID_PROVIDERS = ("auto", "github", "ollama_registry")
PREFS_FILENAME = "download_prefs.json"


@dataclass
class DownloadPrefs:
    provider: str = "auto"
    speed_limit_kbps: int = 0          # 0 = unlimited
    max_connections: int = 4           # 1..8 parallel Range workers
    max_retries: int = 6               # 0..12 retries per segment
    auto_resume: bool = True           # Resume partial downloads automatically
    download_optional_updates: bool = True   # Background auto-download of app updates
    custom_model_path: str = ""        # Optional user-selected local GGUF path

    def to_dict(self) -> Dict[str, Any]:
        return asdict(self)

    @classmethod
    def from_dict(cls, raw: Dict[str, Any]) -> "DownloadPrefs":
        provider = str(raw.get("provider", "auto")).strip().lower()
        if provider not in VALID_PROVIDERS:
            provider = "auto"

        try:
            speed_limit = max(0, min(1_000_000, int(raw.get("speed_limit_kbps", 0))))
        except (TypeError, ValueError):
            speed_limit = 0

        try:
            max_conn = max(1, min(8, int(raw.get("max_connections", 4))))
        except (TypeError, ValueError):
            max_conn = 4

        try:
            max_ret = max(0, min(12, int(raw.get("max_retries", 6))))
        except (TypeError, ValueError):
            max_ret = 6

        return cls(
            provider=provider,
            speed_limit_kbps=speed_limit,
            max_connections=max_conn,
            max_retries=max_ret,
            auto_resume=bool(raw.get("auto_resume", True)),
            download_optional_updates=bool(raw.get("download_optional_updates", False)),
            custom_model_path=str(raw.get("custom_model_path", "")).strip(),
        )


def prefs_path() -> Path:
    ensure_user_dirs()
    return USER_ROOT / PREFS_FILENAME


def load_download_prefs(path: Path | None = None) -> DownloadPrefs:
    target = path or prefs_path()
    if not target.is_file():
        return DownloadPrefs()
    try:
        raw = json.loads(target.read_text(encoding="utf-8"))
        if isinstance(raw, dict):
            return DownloadPrefs.from_dict(raw)
    except Exception:
        pass
    return DownloadPrefs()


def save_download_prefs(prefs: DownloadPrefs, path: Path | None = None) -> DownloadPrefs:
    target = path or prefs_path()
    target.parent.mkdir(parents=True, exist_ok=True)
    pending = target.with_suffix(".tmp")
    pending.write_text(json.dumps(prefs.to_dict(), indent=2) + "\n", encoding="utf-8")
    pending.replace(target)
    return prefs


def resolve_provider_chain(provider_id: str) -> List[Dict[str, str]]:
    """Return ordered list of concrete providers (id, label, url) to try."""
    if provider_id == "github":
        return [PROVIDERS["github"]]
    if provider_id == "ollama_registry":
        return [PROVIDERS["ollama_registry"]]
    return [PROVIDERS["github"], PROVIDERS["ollama_registry"]]


def available_providers_info() -> List[Dict[str, str]]:
    return [
        {"id": p["id"], "label": p["label"]}
        for p in (PROVIDERS["auto"], PROVIDERS["github"], PROVIDERS["ollama_registry"])
    ]

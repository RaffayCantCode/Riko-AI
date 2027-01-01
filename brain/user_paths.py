"""User data directory manager (Documents/Riko AI/).

Keeps all personal conversations, memories, books, logs, and user customization
strictly inside the user's Documents folder—completely separate from the
open-source project/application directory so nothing private is ever committed
to GitHub or mixed with app files.
"""

from pathlib import Path
import json
import os
from typing import Any, Dict


def get_documents_dir() -> Path:
    # Respect explicit override (handy for automated tests or portable USB installs)
    override = os.getenv("RIKO_DATA_DIR")
    if override:
        return Path(override)

    # On Windows, check the standard user Documents folder (handles OneDrive redirection if present)
    home = Path.home()
    candidates = [
        home / "Documents",
        home / "OneDrive" / "Documents",
    ]
    for c in candidates:
        if c.exists():
            return c / "Riko AI"
    return home / "Documents" / "Riko AI"


USER_ROOT = get_documents_dir()
USER_DATA_DIR = USER_ROOT / "data"
USER_BOOKS_DIR = USER_ROOT / "books"
USER_CONFIG_PATH = USER_ROOT / "config.json"

DEFAULT_USER_CONFIG: Dict[str, Any] = {
    "companion_name": "Riko",
    "model": "bundled",
    "vision_model": "",
    "ollama_url": "http://127.0.0.1:11434",
    "personality_note": "",
    "max_history_turns": 12,
}


def ensure_user_dirs() -> None:
    USER_ROOT.mkdir(parents=True, exist_ok=True)
    USER_DATA_DIR.mkdir(parents=True, exist_ok=True)
    USER_BOOKS_DIR.mkdir(parents=True, exist_ok=True)

    # Helpful readme inside the user's personal Books folder
    books_readme = USER_BOOKS_DIR / "README.txt"
    if not books_readme.exists():
        books_readme.write_text(
            "Drop any .pdf, .docx, .doc, .md, .txt, .cbz files or manga image folders here!\n\n"
            "- Riko automatically detects new books in real time and receives them at the door.\n"
            "- They appear on his wooden bookshelf (which expands as your library grows!).\n"
            "- Prefix a filename with 'private_' to keep it hidden during Recording/Safe Mode (F2/F4).\n",
            encoding="utf-8",
        )

    # Create editable config.json on first run so anyone can rename/customize their AI
    if not USER_CONFIG_PATH.exists():
        USER_CONFIG_PATH.write_text(
            json.dumps(DEFAULT_USER_CONFIG, indent=2) + "\n",
            encoding="utf-8",
        )


def load_user_config() -> Dict[str, Any]:
    ensure_user_dirs()
    merged = dict(DEFAULT_USER_CONFIG)
    try:
        raw = json.loads(USER_CONFIG_PATH.read_text(encoding="utf-8"))
        if isinstance(raw, dict):
            merged.update(raw)
    except Exception:
        pass
    return merged

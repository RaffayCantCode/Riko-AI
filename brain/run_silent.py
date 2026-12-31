"""Silent background launcher for the local AI brain (used by pythonw.exe or PyInstaller exe).

Logs cleanly to Documents/Riko AI/data/brain.log and exits silently if port 8765
is already in use.
"""

from pathlib import Path
import socket
import sys

if not getattr(sys, "frozen", False):
    REPO_ROOT = Path(__file__).resolve().parent.parent
    if str(REPO_ROOT) not in sys.path:
        sys.path.insert(0, str(REPO_ROOT))

from brain.user_paths import USER_DATA_DIR, ensure_user_dirs


def _port_in_use(host: str, port: int) -> bool:
    with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as s:
        s.settimeout(0.25)
        return s.connect_ex((host, port)) == 0


def main() -> None:
    if _port_in_use("127.0.0.1", 8765):
        return

    ensure_user_dirs()
    log_path = USER_DATA_DIR / "brain.log"
    log_file = open(log_path, "a", encoding="utf-8", buffering=1)
    if sys.stdout is None:
        sys.stdout = log_file
    if sys.stderr is None:
        sys.stderr = log_file

    import uvicorn
    from brain.server import app

    uvicorn.run(app, host="127.0.0.1", port=8765, log_config=None)


if __name__ == "__main__":
    main()

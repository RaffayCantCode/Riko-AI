"""Silent background launcher for the local AI brain (used by pythonw.exe or PyInstaller exe).

Logs cleanly to Documents/Riko AI/data/brain.log, exits silently if port 8765
is already in use, and watches --parent-pid so it self-terminates automatically
the instant Riko.exe closes (even under PyInstaller --onefile or force-quit!).
"""

from pathlib import Path
import ctypes
import os
import socket
import sys
import threading
import time

if not getattr(sys, "frozen", False):
    REPO_ROOT = Path(__file__).resolve().parent.parent
    if str(REPO_ROOT) not in sys.path:
        sys.path.insert(0, str(REPO_ROOT))

from brain.user_paths import USER_DATA_DIR, ensure_user_dirs


def _port_in_use(host: str, port: int) -> bool:
    with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as s:
        s.settimeout(0.25)
        return s.connect_ex((host, port)) == 0


def _pid_alive(pid: int) -> bool:
    if pid <= 0:
        return False
    if os.name == "nt":
        PROCESS_QUERY_LIMITED_INFORMATION = 0x1000
        STILL_ACTIVE = 259
        handle = ctypes.windll.kernel32.OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, False, pid)
        if not handle:
            return False
        try:
            code = ctypes.c_ulong(0)
            if ctypes.windll.kernel32.GetExitCodeProcess(handle, ctypes.byref(code)):
                return code.value == STILL_ACTIVE
            return False
        finally:
            ctypes.windll.kernel32.CloseHandle(handle)
    try:
        os.kill(pid, 0)
        return True
    except OSError:
        return False


def _start_parent_watchdog(parent_pid: int) -> None:
    def _watch() -> None:
        while True:
            time.sleep(1.0)
            if not _pid_alive(parent_pid):
                os._exit(0)

    t = threading.Thread(target=_watch, daemon=True)
    t.start()


def main() -> None:
    if _port_in_use("127.0.0.1", 8765):
        return

    # Optional --parent-pid=<pid> passed by Riko.exe so we exit automatically when Riko closes
    parent_pid = 0
    for arg in sys.argv[1:]:
        if arg.startswith("--parent-pid="):
            try:
                parent_pid = int(arg.split("=", 1)[1])
            except ValueError:
                pass
    if parent_pid > 0:
        _start_parent_watchdog(parent_pid)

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

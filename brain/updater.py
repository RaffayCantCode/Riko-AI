"""Non-intrusive background auto-updater backed by GitHub Releases.

Flow:
1. Quietly checks GitHub's `/releases/latest` API on startup (never blocks Riko).
2. If a newer semantic version exists with a Windows `.zip` asset, automatically
   downloads and extracts it quietly into `%TEMP%/RikoUpdate/staged/`.
3. Exposes live state (`idle`, `available`, `downloading`, `ready`, `error`) so Godot
   shows a subtle non-intrusive pill ("v1.1.0 ready - Restart to update").
4. When the user clicks Restart, launches a detached atomic swap script that waits
   for Riko.exe & brain_server.exe to exit, updates the executables in place
   (never touching Documents/Riko AI/ or bundled ollama/models/), and relaunches Riko.exe.
"""

from pathlib import Path
import asyncio
import os
import re
import shutil
import subprocess
import tempfile
import zipfile
from typing import Any, Dict, Optional, Tuple
import httpx

from brain.version import APP_VERSION, GITHUB_REPO, MODEL_SHA256


def parse_semver(tag: str) -> Tuple[int, int, int]:
    cleaned = tag.strip().lstrip("vV")
    nums = [int(x) for x in re.findall(r"\d+", cleaned)[:3]]
    while len(nums) < 3:
        nums.append(0)
    return (nums[0], nums[1], nums[2])


class UpdateManager:
    def __init__(self, current_version: str = APP_VERSION, repo: str = GITHUB_REPO) -> None:
        self.current_version = current_version
        self.repo = repo
        self.status: str = "idle" # idle | checking | available | downloading | ready | error
        self.latest_version: str = current_version
        self.release_notes: str = ""
        self.release_url: str = f"https://github.com/{repo}/releases"
        self.asset_url: str = ""
        self.asset_name: str = ""
        self.model_change = False
        self.progress_pct: int = 0
        self.error_msg: str = ""
        self.staged_dir: Optional[Path] = None
        self._lock = asyncio.Lock()

    def snapshot(self) -> Dict[str, Any]:
        return {
            "status": self.status,
            "model_change": self.model_change,
            "current_version": self.current_version,
            "latest_version": self.latest_version,
            "release_notes": self.release_notes,
            "release_url": self.release_url,
            "progress_pct": self.progress_pct,
            "error": self.error_msg,
        }

    async def check_and_stage(self, auto_download: bool = True) -> Dict[str, Any]:
        async with self._lock:
            if self.status in ("downloading", "ready"):
                return self.snapshot()
            self.status = "checking"
            self.error_msg = ""

        api_url = f"https://api.github.com/repos/{self.repo}/releases/latest"
        try:
            async with httpx.AsyncClient(timeout=6.0, follow_redirects=True) as client:
                resp = await client.get(
                    api_url,
                    headers={
                        "Accept": "application/vnd.github+json",
                        "User-Agent": f"Riko-AI/{self.current_version}",
                    },
                )
                if resp.status_code == 404:
                    self.status = "idle"
                    return self.snapshot()
                resp.raise_for_status()
                data = resp.json()
        except Exception:
            # Stay completely silent if offline or rate-limited
            self.status = "idle"
            return self.snapshot()

        tag = str(data.get("tag_name", "")).strip()
        # A compatible model upgrade ships its new checksum and template
        # in the new application ZIP. Never silently replace the pinned model.
        self.model_change = any(
            str(asset.get("name", "")).lower().endswith(".gguf")
            and str(asset.get("digest", "")).startswith("sha256:")
            and asset["digest"] != "sha256:" + MODEL_SHA256
            for asset in data.get("assets", [])
        )
        if not tag or parse_semver(tag) <= parse_semver(self.current_version):
            self.status = "idle"
            return self.snapshot()

        # Find the Windows zip asset in the release
        asset_url = ""
        asset_name = ""
        for asset in data.get("assets", []):
            name = str(asset.get("name", ""))
            url = str(asset.get("browser_download_url", ""))
            if name.lower().endswith(".zip") and ("win" in name.lower() or "riko" in name.lower()):
                asset_url = url
                asset_name = name
                break
        if not asset_url:
            self.status = "idle"
            return self.snapshot()

        self.latest_version = tag.lstrip("vV")
        self.release_notes = str(data.get("body", ""))[:600]
        self.release_url = str(data.get("html_url", self.release_url))
        self.asset_url = asset_url
        self.asset_name = asset_name
        self.status = "available"

        if auto_download:
            asyncio.create_task(self.download_update())
        return self.snapshot()

    async def download_update(self) -> None:
        if not self.asset_url or self.status in ("downloading", "ready"):
            return
        self.status = "downloading"
        self.progress_pct = 0
        self.error_msg = ""

        work_dir = Path(tempfile.gettempdir()) / "RikoUpdate"
        zip_path = work_dir / (self.asset_name or "update.zip")
        staged = work_dir / "staged"

        try:
            if work_dir.exists():
                shutil.rmtree(work_dir, ignore_errors=True)
            work_dir.mkdir(parents=True, exist_ok=True)

            async with httpx.AsyncClient(timeout=300.0, follow_redirects=True) as client:
                async with client.stream(
                    "GET",
                    self.asset_url,
                    headers={"User-Agent": f"Riko-AI/{self.current_version}"},
                ) as resp:
                    resp.raise_for_status()
                    total = int(resp.headers.get("content-length", "0") or "0")
                    downloaded = 0
                    with open(zip_path, "wb") as f:
                        async for chunk in resp.aiter_bytes(chunk_size=131072):
                            f.write(chunk)
                            downloaded += len(chunk)
                            if total > 0:
                                self.progress_pct = min(99, int(downloaded * 100 / total))

            # Extract cleanly in a worker thread
            await asyncio.to_thread(self._extract_zip, zip_path, staged)
            self.staged_dir = self._resolve_payload_root(staged)
            self.progress_pct = 100
            self.status = "ready"
        except Exception as exc:
            self.status = "error"
            self.error_msg = str(exc)

    @staticmethod
    def _extract_zip(zip_path: Path, dest: Path) -> None:
        dest.mkdir(parents=True, exist_ok=True)
        with zipfile.ZipFile(zip_path, "r") as zf:
            zf.extractall(dest)

    @staticmethod
    def _resolve_payload_root(staged: Path) -> Path:
        # Handle zips that contain either Riko.exe at root or inside a single subfolder
        if (staged / "Riko.exe").exists():
            return staged
        for child in staged.iterdir():
            if child.is_dir() and (child / "Riko.exe").exists():
                return child
        return staged

    def launch_apply_helper(self, app_dir: str, app_pid: int) -> Tuple[bool, str]:
        """Spawns a detached PowerShell swap script that updates EXEs after exit and relaunches."""
        if self.status != "ready" or not self.staged_dir or not self.staged_dir.exists():
            return False, "No staged update ready yet."

        target_dir = Path(app_dir)
        if not (target_dir / "Riko.exe").exists():
            return False, "Auto-apply is only used for standalone Riko.exe installs."

        work_dir = Path(tempfile.gettempdir()) / "RikoUpdate"
        ps_script = work_dir / "apply_update.ps1"
        staged_str = str(self.staged_dir).replace("'", "''")
        target_str = str(target_dir).replace("'", "''")
        riko_exe = str(target_dir / "Riko.exe").replace("'", "''")

        script_body = f"""
$ErrorActionPreference = 'SilentlyContinue'
$parentPid = {int(app_pid)}
for ($i = 0; $i -lt 40; $i++) {{
    if (-not (Get-Process -Id $parentPid -ErrorAction SilentlyContinue)) {{ break }}
    Start-Sleep -Milliseconds 250
}}
Start-Sleep -Milliseconds 500
# Only shut down services launched from the installation being updated (supports both brain/ and legacy root layout).
$brainPaths = @(
    (Join-Path '{target_str}' 'brain\\server\\brain_server.exe'),
    (Join-Path '{target_str}' 'brain\\brain_server.exe'),
    (Join-Path '{target_str}' 'brain_server.exe'),
    (Join-Path '{target_str}' 'brain\\ollama\\ollama.exe'),
    (Join-Path '{target_str}' 'ollama\\ollama.exe')
)
Get-Process -Name 'brain_server', 'ollama' -ErrorAction SilentlyContinue |
    Where-Object {{ $_.Path -in $brainPaths }} |
    Stop-Process -Force
Start-Sleep -Milliseconds 400

# Cleanly replace versioned brain/server and brain/ollama folders so stale DLLs never linger
if (Test-Path (Join-Path '{staged_str}' 'brain\\server')) {{
    Remove-Item -Path (Join-Path '{target_str}' 'brain\\server') -Recurse -Force -ErrorAction SilentlyContinue
}}
if (Test-Path (Join-Path '{staged_str}' 'brain\\ollama')) {{
    Remove-Item -Path (Join-Path '{target_str}' 'brain\\ollama') -Recurse -Force -ErrorAction SilentlyContinue
}}

# Merge updated app files (preserves Documents/Riko AI/ and cached models in %LOCALAPPDATA%/Riko AI/models)
Get-ChildItem -Path '{staged_str}' | ForEach-Object {{
    Copy-Item -Path $_.FullName -Destination '{target_str}' -Recurse -Force
}}

# Clean up obsolete v1.0/v1.1 root-level runtime files once brain/ layout is installed
if (Test-Path (Join-Path '{target_str}' 'brain\\server\\brain_server.exe')) {{
    Remove-Item -Path (Join-Path '{target_str}' 'brain_server.exe') -Force -ErrorAction SilentlyContinue
    Remove-Item -Path (Join-Path '{target_str}' 'Notice.txt') -Force -ErrorAction SilentlyContinue
    if (Test-Path (Join-Path '{target_str}' 'brain\\ollama\\ollama.exe')) {{
        Remove-Item -Path (Join-Path '{target_str}' 'ollama') -Recurse -Force -ErrorAction SilentlyContinue
    }}
}}

Start-Process -FilePath '{riko_exe}'
Start-Sleep -Seconds 2
Remove-Item -Path '{str(work_dir).replace("'", "''")}' -Recurse -Force -ErrorAction SilentlyContinue
"""
        ps_script.write_text(script_body, encoding="utf-8")

        creation_flags = 0x00000008 | 0x08000000 if os.name == "nt" else 0 # DETACHED_PROCESS | CREATE_NO_WINDOW
        subprocess.Popen(
            ["powershell.exe", "-NoProfile", "-ExecutionPolicy", "Bypass", "-File", str(ps_script)],
            creationflags=creation_flags,
        )
        return True, "Applying update and restarting..."

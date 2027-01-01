"""Real-time background Books folder monitor & async indexing queue.

- Continuously monitors `Documents/Riko AI/books/` (including subfolders) without requiring restart.
- Waits until newly dropped/copied files stop changing size/mtime before reading them.
- Detects added, renamed/moved, deleted, duplicate, and corrupted/unsupported files gracefully.
- Indexes asynchronously in the background with live progress tracking without interrupting Riko.
- Queues newly arrived books into `pending_deliveries` so Godot triggers the Doorbell Delivery Sequence!
"""

import asyncio
from contextlib import suppress
from pathlib import Path
import time
from typing import Any, Dict, List, Optional, Tuple

from brain.doc_extractor import IGNORED_FILENAMES, SUPPORTED_FILE_EXTENSIONS, is_manga_folder
from brain.knowledge_store import KnowledgeStore

TEMP_DOWNLOAD_SUFFIXES = {".tmp", ".part", ".crdownload", ".download", ".partial"}


def _entry_fingerprint(path: Path) -> Optional[Tuple[int, float]]:
    """Lightweight (size, mtime) snapshot to verify a file/folder has finished copying."""
    try:
        if path.is_file():
            st = path.stat()
            return (st.st_size, st.st_mtime)
        if path.is_dir():
            total_sz = 0
            max_mt = path.stat().st_mtime
            for child in path.iterdir():
                if child.is_file():
                    st = child.stat()
                    total_sz += st.st_size
                    if st.st_mtime > max_mt:
                        max_mt = st.st_mtime
            return (total_sz, max_mt)
    except OSError:
        return None
    return None


class BookWatcher:
    def __init__(
        self,
        kb: KnowledgeStore,
        get_ollama_url,
        get_active_model,
        get_vision_model,
        poll_interval: float = 1.5,
    ) -> None:
        self.kb = kb
        self._get_ollama_url = get_ollama_url
        self._get_active_model = get_active_model
        self._get_vision_model = get_vision_model
        self.poll_interval = poll_interval

        self._task: Optional[asyncio.Task] = None
        self._stop = False
        self._bootstrapped = False

        # Copy-stability tracker: resolved_path -> (last_fingerprint, first_stable_ts)
        self._staging: Dict[str, Tuple[Tuple[int, float], float]] = {}
        # Active / recent background indexing jobs: resolved_path -> job dict
        self.indexing_jobs: Dict[str, Dict[str, Any]] = {}
        # Failed / unsupported files remembered so we don't spin endlessly on corrupted files
        self._failed_mtime: Dict[str, float] = {}
        # Newly arrived books waiting for Riko's in-game doorbell delivery sequence
        self._pending_deliveries: List[Dict[str, Any]] = []
        self._delivery_lock = asyncio.Lock()

    def start(self) -> None:
        if self._task and not self._task.done():
            return
        self._stop = False
        self._task = asyncio.create_task(self._loop())

    async def stop(self) -> None:
        self._stop = True
        if self._task and not self._task.done():
            self._task.cancel()
            with suppress(asyncio.CancelledError):
                await self._task

    def queue_delivery(self, book_info: Dict[str, Any]) -> None:
        doc_id = book_info.get("doc_id")
        if any(d.get("doc_id") == doc_id for d in self._pending_deliveries):
            return
        self._pending_deliveries.append({
            "doc_id": doc_id,
            "title": book_info.get("title", "New Book"),
            "doc_type": book_info.get("doc_type", "book"),
            "file_format": book_info.get("file_format", "txt"),
            "page_count": book_info.get("page_count", 1),
            "visual_status": book_info.get("visual_status", "text_only"),
            "arrived_at": time.time(),
        })

    def pop_deliveries(self) -> List[Dict[str, Any]]:
        items = list(self._pending_deliveries)
        self._pending_deliveries.clear()
        return items

    def active_jobs_snapshot(self) -> List[Dict[str, Any]]:
        return [
            dict(job)
            for job in self.indexing_jobs.values()
            if job.get("status") in ("waiting_copy", "indexing", "error")
        ]

    async def _loop(self) -> None:
        # Initial quiet scan on startup (registers existing pre-placed files without ringing the doorbell)
        await self.scan_once(emit_deliveries=False)
        self._bootstrapped = True

        while not self._stop:
            await asyncio.sleep(self.poll_interval)
            try:
                await self.scan_once(emit_deliveries=True)
            except asyncio.CancelledError:
                raise
            except Exception:
                continue

    async def scan_once(self, emit_deliveries: bool = True) -> List[Dict[str, Any]]:
        """Single non-blocking folder scan cycle (safe to call from tests too!)."""
        if not self.kb.books_dir.exists():
            return []

        entries = await asyncio.to_thread(self.kb.discover_book_entries)
        active_paths = {str(p.resolve()) for p in entries}

        newly_indexed: List[Dict[str, Any]] = []
        now = time.monotonic()

        # First pass: handle renames/moves/duplicates BEFORE pruning deleted paths so reading progress is preserved!
        for path in entries:
            if path.suffix.lower() in TEMP_DOWNLOAD_SUFFIXES:
                continue
            resolved = str(path.resolve())
            if resolved in self.indexing_jobs and self.indexing_jobs[resolved].get("status") == "indexing":
                continue

            fp = _entry_fingerprint(path)
            if fp is None or fp[0] <= 0:
                continue

            # Skip previously failed unchanged file until modified
            if self._failed_mtime.get(resolved) == fp[1]:
                continue

            kind, _existing = await asyncio.to_thread(self.kb.handle_rename_or_duplicate, path)
            if kind in ("existing", "renamed", "duplicate"):
                self._staging.pop(resolved, None)
                continue

            # Stability check: when running live (emit_deliveries=True), verify file finished copying!
            if emit_deliveries and self._bootstrapped:
                prev = self._staging.get(resolved)
                if prev is None or prev[0] != fp:
                    self._staging[resolved] = (fp, now)
                    self.indexing_jobs[resolved] = {
                        "title": path.stem,
                        "status": "waiting_copy",
                        "progress": 5,
                        "error": "",
                    }
                    continue
                if now - prev[1] < max(0.8, self.poll_interval * 0.85):
                    continue
                self._staging.pop(resolved, None)

            # Ready to index asynchronously in background!
            self.indexing_jobs[resolved] = {
                "title": path.stem.replace("_", " ").replace("-", " ").strip() or path.name,
                "status": "indexing",
                "progress": 10,
                "error": "",
            }

            def _on_prog(pct: int, key: str = resolved) -> None:
                if key in self.indexing_jobs:
                    self.indexing_jobs[key]["progress"] = pct

            try:
                vis = "private" if path.stem.lower().startswith("private_") else "public"
                res = await self.kb.ingest_file_with_visuals(
                    file_path=path,
                    ollama_url=self._get_ollama_url(),
                    active_model=self._get_active_model(),
                    configured_vision_model=self._get_vision_model(),
                    visibility=vis,
                    copy_to_books_dir=False,
                    progress_cb=_on_prog,
                )
                self.indexing_jobs.pop(resolved, None)
                newly_indexed.append(res)
                if emit_deliveries:
                    self.queue_delivery(res)
            except Exception as exc:
                self._failed_mtime[resolved] = fp[1]
                self.indexing_jobs[resolved] = {
                    "title": path.stem,
                    "status": "error",
                    "progress": 0,
                    "error": str(exc)[:140],
                }

        # Clean up truly deleted books from DB & staging AFTER renames were matched
        await asyncio.to_thread(self.kb.remove_missing_sources, active_paths)
        for stale in list(self._staging.keys()):
            if stale not in active_paths:
                self._staging.pop(stale, None)
                self.indexing_jobs.pop(stale, None)

        return newly_indexed

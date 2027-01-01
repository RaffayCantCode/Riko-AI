"""Living Bookshelf & Multi-Format / Illustrated / Manga Gradual Reading RAG Store.

Extends the existing SQLite + FTS5 knowledge store cleanly via safe schema migrations:
- Preserves existing books, chunks, memories, and reading progress.
- Supports PDF (text + scanned/illustrated/manga), DOCX (headings/paragraphs/tables/images),
  DOC, Markdown, TXT, CBZ archives, and manga image folders.
- Stores page-level visual references, cached OCR/vision summaries, cover thumbnails,
  and tracked characters cleanly separated from long-term personal memories.
- Handles duplicate detection, renames/moves (preserving progress!), and deletions.
- Enforces `chunks_read` (no spoilers ahead of where Riko has read!) and `recording_safe`.
"""

import asyncio
from contextlib import contextmanager
import json
import math
from pathlib import Path
import re
import shutil
import sqlite3
import time
from typing import Any, Callable, Dict, Iterator, List, Optional

from brain.doc_extractor import (
    IGNORED_FILENAMES,
    SUPPORTED_FILE_EXTENSIONS,
    ExtractedDocument,
    ExtractedSection,
    compute_source_hash,
    extract_document,
    is_manga_folder,
)
from brain.user_paths import USER_BOOKS_DIR, USER_DATA_DIR, ensure_user_dirs
from brain.vision_pipeline import (
    analyze_page_visual,
    detect_vision_capabilities,
    load_page_cache,
    run_local_ocr,
    save_page_cache,
)

ensure_user_dirs()
BOOKS_DIR = USER_BOOKS_DIR
DEFAULT_KB_PATH = USER_DATA_DIR / "knowledge.db"
BOOK_CACHE_DIR = USER_DATA_DIR / "book_cache"

SUPPORTED_EXTENSIONS = SUPPORTED_FILE_EXTENSIONS


def chunk_text(text: str, chunk_size: int = 650, overlap: int = 120) -> List[str]:
    cleaned = re.sub(r"\r\n?", "\n", text).strip()
    if not cleaned:
        return []
    paragraphs = [p.strip() for p in re.split(r"\n\s*\n", cleaned) if p.strip()]
    chunks: List[str] = []
    buf = ""
    for para in paragraphs:
        if len(buf) + len(para) + 2 <= chunk_size:
            buf = f"{buf}\n\n{para}".strip()
        else:
            if buf:
                chunks.append(buf)
                tail = buf[-overlap:].strip() if overlap > 0 and len(buf) > overlap else ""
                buf = f"{tail}\n\n{para}".strip() if tail else para
            else:
                buf = para
            while len(buf) > chunk_size:
                chunks.append(buf[:chunk_size].strip())
                buf = buf[chunk_size - overlap:].strip()
    if buf:
        chunks.append(buf)
    return chunks


def _chunk_sections(sections: List[ExtractedSection], chunk_size: int = 650) -> List[Dict[str, Any]]:
    out: List[Dict[str, Any]] = []
    for sec in sections:
        parts = chunk_text(sec.text, chunk_size=chunk_size, overlap=100)
        for p in parts:
            prefix = ""
            if sec.chapter:
                prefix = f"[{sec.chapter} · p.{sec.page_number}]\n"
            elif sec.page_number > 0:
                prefix = f"[p.{sec.page_number}]\n"
            out.append({
                "chapter": sec.chapter,
                "page_number": sec.page_number,
                "chunk_type": sec.chunk_type,
                "content": f"{prefix}{p}".strip(),
            })
    return out


def _tokenize(text: str) -> List[str]:
    return [t for t in re.findall(r"[a-zA-Z0-9']+", text.lower()) if len(t) >= 2]


def _cosine(a: List[float], b: List[float]) -> float:
    if not a or not b or len(a) != len(b):
        return 0.0
    dot = sum(x * y for x, y in zip(a, b))
    na = math.sqrt(sum(x * x for x in a))
    nb = math.sqrt(sum(y * y for y in b))
    if na == 0.0 or nb == 0.0:
        return 0.0
    return dot / (na * nb)


def _compute_status(chunks_read: int, chunk_count: int) -> str:
    if chunk_count <= 0 or chunks_read <= 0:
        return "unread"
    if chunks_read >= chunk_count:
        return "finished"
    return "reading"


class KnowledgeStore:
    def __init__(
        self,
        db_path: Path = DEFAULT_KB_PATH,
        books_dir: Path = BOOKS_DIR,
        cache_dir: Path = BOOK_CACHE_DIR,
    ) -> None:
        self.db_path = db_path
        self.books_dir = books_dir
        self.cache_dir = cache_dir
        self.db_path.parent.mkdir(parents=True, exist_ok=True)
        self.books_dir.mkdir(parents=True, exist_ok=True)
        self.cache_dir.mkdir(parents=True, exist_ok=True)
        self._init_schema()

    @contextmanager
    def _connect(self) -> Iterator[sqlite3.Connection]:
        conn = sqlite3.connect(str(self.db_path), timeout=15.0)
        conn.row_factory = sqlite3.Row
        conn.execute("PRAGMA foreign_keys = ON")
        try:
            with conn:
                yield conn
        finally:
            conn.close()

    def _init_schema(self) -> None:
        with self._connect() as conn:
            conn.executescript(
                """
                CREATE TABLE IF NOT EXISTS documents (
                    id INTEGER PRIMARY KEY AUTOINCREMENT,
                    title TEXT NOT NULL,
                    source_path TEXT NOT NULL,
                    visibility TEXT NOT NULL DEFAULT 'public',
                    chunk_count INTEGER NOT NULL DEFAULT 0,
                    chunks_read INTEGER NOT NULL DEFAULT 0,
                    status TEXT NOT NULL DEFAULT 'unread',
                    ingested_at REAL NOT NULL,
                    last_read_at REAL DEFAULT NULL
                );

                CREATE TABLE IF NOT EXISTS chunks (
                    id INTEGER PRIMARY KEY AUTOINCREMENT,
                    doc_id INTEGER NOT NULL REFERENCES documents(id) ON DELETE CASCADE,
                    chunk_index INTEGER NOT NULL,
                    content TEXT NOT NULL,
                    embedding_json TEXT DEFAULT NULL
                );

                CREATE TABLE IF NOT EXISTS book_pages (
                    id INTEGER PRIMARY KEY AUTOINCREMENT,
                    doc_id INTEGER NOT NULL REFERENCES documents(id) ON DELETE CASCADE,
                    page_number INTEGER NOT NULL,
                    page_hash TEXT NOT NULL DEFAULT '',
                    image_path TEXT NOT NULL DEFAULT '',
                    ocr_text TEXT NOT NULL DEFAULT '',
                    visual_summary TEXT NOT NULL DEFAULT '',
                    characters_json TEXT NOT NULL DEFAULT '[]',
                    is_manga_page INTEGER NOT NULL DEFAULT 0
                );

                CREATE VIRTUAL TABLE IF NOT EXISTS chunks_fts USING fts5(
                    content,
                    content='chunks',
                    content_rowid='id'
                );

                CREATE TRIGGER IF NOT EXISTS chunks_ai AFTER INSERT ON chunks BEGIN
                    INSERT INTO chunks_fts(rowid, content) VALUES (new.id, new.content);
                END;

                CREATE TRIGGER IF NOT EXISTS chunks_ad AFTER DELETE ON chunks BEGIN
                    INSERT INTO chunks_fts(chunks_fts, rowid, content) VALUES ('delete', old.id, old.content);
                END;
                """
            )
            # Safe additive migrations so existing saves/indexes are 100% preserved
            doc_cols = {r["name"] for r in conn.execute("PRAGMA table_info(documents)").fetchall()}
            doc_migrations = [
                ("chunks_read", "INTEGER NOT NULL DEFAULT 0"),
                ("status", "TEXT NOT NULL DEFAULT 'unread'"),
                ("last_read_at", "REAL DEFAULT NULL"),
                ("file_hash", "TEXT NOT NULL DEFAULT ''"),
                ("doc_type", "TEXT NOT NULL DEFAULT 'book'"),
                ("file_format", "TEXT NOT NULL DEFAULT 'txt'"),
                ("page_count", "INTEGER NOT NULL DEFAULT 1"),
                ("cover_path", "TEXT NOT NULL DEFAULT ''"),
                ("visual_status", "TEXT NOT NULL DEFAULT 'text_only'"),
                ("index_status", "TEXT NOT NULL DEFAULT 'ready'"),
                ("index_progress", "INTEGER NOT NULL DEFAULT 100"),
                ("error_msg", "TEXT NOT NULL DEFAULT ''"),
                ("characters_json", "TEXT NOT NULL DEFAULT '[]'"),
            ]
            for col_name, col_def in doc_migrations:
                if col_name not in doc_cols:
                    conn.execute(f"ALTER TABLE documents ADD COLUMN {col_name} {col_def}")

            chunk_cols = {r["name"] for r in conn.execute("PRAGMA table_info(chunks)").fetchall()}
            chunk_migrations = [
                ("chapter", "TEXT NOT NULL DEFAULT ''"),
                ("page_number", "INTEGER NOT NULL DEFAULT 1"),
                ("chunk_type", "TEXT NOT NULL DEFAULT 'text'"),
            ]
            for col_name, col_def in chunk_migrations:
                if col_name not in chunk_cols:
                    conn.execute(f"ALTER TABLE chunks ADD COLUMN {col_name} {col_def}")

    def discover_book_entries(self) -> List[Path]:
        """Recursively discovers supported book files AND manga image folders inside books_dir."""
        entries: List[Path] = []
        if not self.books_dir.exists():
            return entries

        def _walk(directory: Path) -> None:
            try:
                children = sorted(directory.iterdir(), key=lambda p: p.name.lower())
            except OSError:
                return
            for item in children:
                if item.name.startswith(".") or item.name.lower() in IGNORED_FILENAMES:
                    continue
                if item.is_dir():
                    if is_manga_folder(item):
                        entries.append(item)
                    else:
                        _walk(item)
                elif item.is_file():
                    if item.suffix.lower() in SUPPORTED_FILE_EXTENSIONS:
                        entries.append(item)

        _walk(self.books_dir)
        return entries

    def remove_missing_sources(self, active_paths: set[str]) -> List[str]:
        """Removes books whose source files/folders were deleted from the Books folder."""
        removed_titles: List[str] = []
        with self._connect() as conn:
            rows = conn.execute("SELECT id, title, source_path FROM documents").fetchall()
            for r in rows:
                src = str(r["source_path"])
                if src not in active_paths and not Path(src).exists():
                    conn.execute("DELETE FROM book_pages WHERE doc_id = ?", (r["id"],))
                    conn.execute("DELETE FROM chunks WHERE doc_id = ?", (r["id"],))
                    conn.execute("DELETE FROM documents WHERE id = ?", (r["id"],))
                    removed_titles.append(str(r["title"]))
        return removed_titles

    def find_by_hash(self, file_hash: str) -> Optional[Dict[str, Any]]:
        if not file_hash:
            return None
        with self._connect() as conn:
            row = conn.execute(
                "SELECT * FROM documents WHERE file_hash = ? LIMIT 1",
                (file_hash,),
            ).fetchone()
            return dict(row) if row else None

    def handle_rename_or_duplicate(self, path: Path) -> Tuple[str, Optional[Dict[str, Any]]]:
        """Detects if `path` is already indexed, renamed/moved, or an exact duplicate.

        Returns ('existing' | 'renamed' | 'duplicate' | 'new', doc_dict_or_None).
        """
        resolved = str(path.resolve())
        with self._connect() as conn:
            exact = conn.execute(
                "SELECT * FROM documents WHERE source_path = ?",
                (resolved,),
            ).fetchone()
            if exact:
                return "existing", dict(exact)

        try:
            fhash = compute_source_hash(path)
        except OSError:
            return "new", None

        existing = self.find_by_hash(fhash)
        if not existing:
            return "new", None

        old_path = Path(str(existing["source_path"]))
        if not old_path.exists():
            # File was renamed or moved inside Books/: update path & title while preserving reading progress!
            new_title = path.stem.replace("_", " ").replace("-", " ").strip() or existing["title"]
            with self._connect() as conn:
                conn.execute(
                    "UPDATE documents SET source_path = ?, title = ? WHERE id = ?",
                    (resolved, new_title, existing["id"]),
                )
            existing["source_path"] = resolved
            existing["title"] = new_title
            return "renamed", existing

        # Both old_path and new path exist with identical content hash -> duplicate!
        return "duplicate", existing

    def sync_books_folder(self) -> List[Dict[str, Any]]:
        """Scans `books/` (including subfolders), handles renames/duplicates, removes deleted entries,
        and registers any new books as UNREAD on Riko's bookshelf."""
        newly_added: List[Dict[str, Any]] = []
        if not self.books_dir.exists():
            return newly_added

        entries = self.discover_book_entries()
        active_resolved = {str(p.resolve()) for p in entries}

        for item in entries:
            kind, _doc = self.handle_rename_or_duplicate(item)
            if kind in ("existing", "renamed", "duplicate"):
                continue
            try:
                vis = "private" if item.stem.lower().startswith("private_") else "public"
                res = self.ingest_file(item, visibility=vis, copy_to_books_dir=False)
                newly_added.append(res)
            except Exception:
                continue

        self.remove_missing_sources(active_resolved)
        return newly_added

    def _store_extracted_doc(
        self,
        extracted: ExtractedDocument,
        chunks_data: List[Dict[str, Any]],
        pages_records: List[Dict[str, Any]],
        visibility: str,
        visual_status: str,
        characters: List[str],
    ) -> Dict[str, Any]:
        resolved_str = str(extracted.source_path.resolve())
        vis = "private" if visibility == "private" else "public"
        cover_str = str(extracted.cover_path.resolve()) if extracted.cover_path and extracted.cover_path.is_file() else ""

        with self._connect() as conn:
            old = conn.execute(
                "SELECT id, chunks_read FROM documents WHERE source_path = ? OR (file_hash != '' AND file_hash = ?)",
                (resolved_str, extracted.content_hash),
            ).fetchone()
            preserved_read = 0
            if old:
                preserved_read = min(int(old["chunks_read"]), len(chunks_data))
                conn.execute("DELETE FROM book_pages WHERE doc_id = ?", (old["id"],))
                conn.execute("DELETE FROM chunks WHERE doc_id = ?", (old["id"],))
                conn.execute("DELETE FROM documents WHERE id = ?", (old["id"],))

            status = _compute_status(preserved_read, len(chunks_data))
            cur = conn.execute(
                """
                INSERT INTO documents (
                    title, source_path, visibility, chunk_count, chunks_read, status, ingested_at,
                    file_hash, doc_type, file_format, page_count, cover_path, visual_status,
                    index_status, index_progress, error_msg, characters_json
                )
                VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 'ready', 100, '', ?)
                """,
                (
                    extracted.title,
                    resolved_str,
                    vis,
                    len(chunks_data),
                    preserved_read,
                    status,
                    time.time(),
                    extracted.content_hash,
                    extracted.doc_type,
                    extracted.file_format,
                    extracted.page_count,
                    cover_str,
                    visual_status,
                    json.dumps(characters[:24]),
                ),
            )
            doc_id = int(cur.lastrowid)

            for idx, ch in enumerate(chunks_data):
                conn.execute(
                    """
                    INSERT INTO chunks (doc_id, chunk_index, content, chapter, page_number, chunk_type)
                    VALUES (?, ?, ?, ?, ?, ?)
                    """,
                    (
                        doc_id,
                        idx,
                        ch["content"],
                        ch.get("chapter", ""),
                        int(ch.get("page_number", 1)),
                        ch.get("chunk_type", "text"),
                    ),
                )

            for pr in pages_records:
                conn.execute(
                    """
                    INSERT INTO book_pages (
                        doc_id, page_number, page_hash, image_path, ocr_text,
                        visual_summary, characters_json, is_manga_page
                    )
                    VALUES (?, ?, ?, ?, ?, ?, ?, ?)
                    """,
                    (
                        doc_id,
                        int(pr["page_number"]),
                        str(pr.get("page_hash", "")),
                        str(pr.get("image_path", "")),
                        str(pr.get("ocr_text", "")),
                        str(pr.get("visual_summary", "")),
                        json.dumps(pr.get("characters", [])),
                        1 if pr.get("is_manga_page") else 0,
                    ),
                )

        pct = int(round((preserved_read / len(chunks_data)) * 100)) if chunks_data else 0
        return {
            "doc_id": doc_id,
            "title": extracted.title,
            "chunks": len(chunks_data),
            "chunks_read": preserved_read,
            "progress_pct": pct,
            "status": status,
            "visibility": vis,
            "doc_type": extracted.doc_type,
            "file_format": extracted.file_format,
            "page_count": extracted.page_count,
            "visual_status": visual_status,
            "cover_path": cover_str,
            "characters": characters[:12],
        }

    def ingest_file(
        self,
        file_path: Path,
        title: Optional[str] = None,
        visibility: str = "public",
        copy_to_books_dir: bool = True,
        progress_cb: Optional[Callable[[int], None]] = None,
    ) -> Dict[str, Any]:
        """Synchronously extracts & indexes a file or manga folder as UNREAD (chunks_read = 0)."""
        path = Path(file_path)
        if not path.exists():
            raise FileNotFoundError(f"File not found: {path}")

        if copy_to_books_dir and path.is_file():
            try:
                dest = self.books_dir / path.name
                if path.resolve() != dest.resolve():
                    shutil.copy2(str(path), str(dest))
                    path = dest
            except Exception:
                pass

        extracted = extract_document(path, self.cache_dir, title=title, progress_cb=progress_cb)
        chunks_data = _chunk_sections(extracted.sections)

        # Build page records (using cached OCR/vision if already processed on disk!)
        page_cache_file = self.cache_dir / extracted.content_hash[:16] / "pages_cache.json"
        page_cache = load_page_cache(page_cache_file)
        pages_records: List[Dict[str, Any]] = []
        all_characters: List[str] = []
        any_visual_analyzed = False
        any_ocr = False

        for pi in extracted.page_images:
            cached = page_cache.get(pi.page_hash, {})
            ocr_txt = str(cached.get("ocr_text", ""))
            vis_sum = str(cached.get("visual_summary", ""))
            chars = list(cached.get("characters", []))
            if vis_sum:
                any_visual_analyzed = True
            if ocr_txt:
                any_ocr = True
            for c in chars:
                if c not in all_characters:
                    all_characters.append(c)
            pages_records.append({
                "page_number": pi.page_number,
                "page_hash": pi.page_hash,
                "image_path": str(pi.image_path),
                "ocr_text": ocr_txt,
                "visual_summary": vis_sum,
                "characters": chars,
                "is_manga_page": pi.is_manga_page,
            })
            # Index visual/OCR content into chunks if present
            parts = []
            if vis_sum:
                parts.append(f"Visual scene: {vis_sum}")
            if ocr_txt:
                parts.append(f"Dialogue / text: {ocr_txt}")
            if parts:
                label = "Manga" if pi.is_manga_page else "Illustration"
                chunks_data.append({
                    "chapter": f"{label} Page {pi.page_number}",
                    "page_number": pi.page_number,
                    "chunk_type": "manga_page" if pi.is_manga_page else "visual",
                    "content": f"[{label} p.{pi.page_number}]\n" + "\n".join(parts),
                })

        if not chunks_data and extracted.page_images:
            # Image-only manga/scanned PDF before vision/OCR analysis: create structured page placeholders
            for pi in extracted.page_images:
                label = "Manga" if pi.is_manga_page else "Illustrated"
                chunks_data.append({
                    "chapter": f"{label} Page {pi.page_number}",
                    "page_number": pi.page_number,
                    "chunk_type": "manga_page" if pi.is_manga_page else "visual",
                    "content": f"[{label} p.{pi.page_number}] Visual page saved from '{extracted.title}'.",
                })

        if not chunks_data:
            raise ValueError("Document had no readable text or pages")

        if not extracted.page_images:
            visual_status = "text_only"
        elif any_visual_analyzed:
            visual_status = "analyzed"
        elif any_ocr:
            visual_status = "ocr_only"
        else:
            visual_status = "needs_vision_model"

        return self._store_extracted_doc(
            extracted, chunks_data, pages_records, visibility, visual_status, all_characters
        )

    async def ingest_file_with_visuals(
        self,
        file_path: Path,
        ollama_url: str,
        active_model: str,
        configured_vision_model: str = "",
        title: Optional[str] = None,
        visibility: str = "public",
        copy_to_books_dir: bool = True,
        progress_cb: Optional[Callable[[int], None]] = None,
    ) -> Dict[str, Any]:
        """Async full ingestion: extracts multi-format text + runs cached OCR & Vision AI on pages."""
        path = Path(file_path)
        if not path.exists():
            raise FileNotFoundError(f"File not found: {path}")

        if copy_to_books_dir and path.is_file():
            dest = self.books_dir / path.name
            if path.resolve() != dest.resolve():
                await asyncio.to_thread(shutil.copy2, str(path), str(dest))
                path = dest

        extracted = await asyncio.to_thread(extract_document, path, self.cache_dir, title, progress_cb)
        chunks_data = _chunk_sections(extracted.sections)

        pages_records: List[Dict[str, Any]] = []
        all_characters: List[str] = []
        any_visual = False
        any_ocr = False

        if extracted.page_images:
            caps = await detect_vision_capabilities(ollama_url, active_model, configured_vision_model)
            page_cache_file = self.cache_dir / extracted.content_hash[:16] / "pages_cache.json"
            page_cache = await asyncio.to_thread(load_page_cache, page_cache_file)
            cache_dirty = False
            total_pages = len(extracted.page_images)

            for idx, pi in enumerate(extracted.page_images, start=1):
                entry = dict(page_cache.get(pi.page_hash, {}))
                ocr_txt = str(entry.get("ocr_text", ""))
                vis_sum = str(entry.get("visual_summary", ""))
                chars = list(entry.get("characters", []))

                # Run cached local OCR for manga / low-text pages if OCR is available
                if not ocr_txt and caps["ocr_available"] and (pi.is_manga_page or not pi.embedded_text):
                    ocr_txt = await asyncio.to_thread(run_local_ocr, pi.image_path, caps["ocr_engine"])
                    if ocr_txt:
                        entry["ocr_text"] = ocr_txt
                        cache_dirty = True

                # Run Vision AI understanding when a local vision model is available (cap 30 pages per pass for speed)
                if not vis_sum and caps["vision_available"] and idx <= 30:
                    vis_sum, new_chars = await analyze_page_visual(
                        image_path=pi.image_path,
                        page_number=pi.page_number,
                        is_manga=pi.is_manga_page,
                        ocr_text=ocr_txt or pi.embedded_text,
                        known_characters=all_characters,
                        vision_endpoint=caps["vision_endpoint"],
                        vision_model=caps["vision_model"],
                    )
                    if vis_sum:
                        entry["visual_summary"] = vis_sum
                        entry["characters"] = new_chars
                        chars = new_chars
                        cache_dirty = True

                if cache_dirty:
                    page_cache[pi.page_hash] = entry

                if vis_sum:
                    any_visual = True
                if ocr_txt:
                    any_ocr = True
                for c in chars:
                    if c not in all_characters:
                        all_characters.append(c)

                pages_records.append({
                    "page_number": pi.page_number,
                    "page_hash": pi.page_hash,
                    "image_path": str(pi.image_path),
                    "ocr_text": ocr_txt,
                    "visual_summary": vis_sum,
                    "characters": chars,
                    "is_manga_page": pi.is_manga_page,
                })

                parts = []
                if vis_sum:
                    parts.append(f"Visual scene: {vis_sum}")
                if ocr_txt:
                    parts.append(f"Dialogue / text: {ocr_txt}")
                if parts:
                    label = "Manga" if pi.is_manga_page else "Illustration"
                    chunks_data.append({
                        "chapter": f"{label} Page {pi.page_number}",
                        "page_number": pi.page_number,
                        "chunk_type": "manga_page" if pi.is_manga_page else "visual",
                        "content": f"[{label} p.{pi.page_number}]\n" + "\n".join(parts),
                    })

                if progress_cb and total_pages > 0:
                    progress_cb(min(98, int(70 + (idx / total_pages) * 28)))

            if cache_dirty:
                await asyncio.to_thread(save_page_cache, page_cache_file, page_cache)

        if not chunks_data and extracted.page_images:
            for pi in extracted.page_images:
                label = "Manga" if pi.is_manga_page else "Illustrated"
                chunks_data.append({
                    "chapter": f"{label} Page {pi.page_number}",
                    "page_number": pi.page_number,
                    "chunk_type": "manga_page" if pi.is_manga_page else "visual",
                    "content": (
                        f"[{label} p.{pi.page_number}] Visual page saved from '{extracted.title}'. "
                        "(No local vision model installed yet to inspect the artwork visually.)"
                    ),
                })

        if not chunks_data:
            raise ValueError("Document had no readable text or visual pages")

        if not extracted.page_images:
            visual_status = "text_only"
        elif any_visual:
            visual_status = "analyzed"
        elif any_ocr:
            visual_status = "ocr_only"
        else:
            visual_status = "needs_vision_model"

        res = await asyncio.to_thread(
            self._store_extracted_doc,
            extracted,
            chunks_data,
            pages_records,
            visibility,
            visual_status,
            all_characters,
        )
        if progress_cb:
            progress_cb(100)
        return res

    def get_cover_path(self, doc_id: int) -> Optional[Path]:
        with self._connect() as conn:
            row = conn.execute("SELECT cover_path FROM documents WHERE id = ?", (doc_id,)).fetchone()
            if not row or not row["cover_path"]:
                return None
            p = Path(str(row["cover_path"]))
            return p if p.is_file() else None

    def get_document_pages(self, doc_id: int) -> List[Dict[str, Any]]:
        with self._connect() as conn:
            rows = conn.execute(
                "SELECT * FROM book_pages WHERE doc_id = ? ORDER BY page_number ASC",
                (doc_id,),
            ).fetchall()
            out = []
            for r in rows:
                d = dict(r)
                try:
                    d["characters"] = json.loads(d.pop("characters_json", "[]"))
                except Exception:
                    d["characters"] = []
                out.append(d)
            return out

    def advance_reading(self, doc_id: Optional[int] = None, pages: int = 1) -> Optional[Dict[str, Any]]:
        """Advances Riko's real reading progress on an in-progress or unread book."""
        with self._connect() as conn:
            if doc_id is not None:
                row = conn.execute("SELECT * FROM documents WHERE id = ?", (doc_id,)).fetchone()
            else:
                row = conn.execute(
                    """
                    SELECT * FROM documents
                    WHERE status IN ('reading', 'unread') AND index_status = 'ready'
                    ORDER BY CASE WHEN status = 'reading' THEN 0 ELSE 1 END, ingested_at DESC
                    LIMIT 1
                    """
                ).fetchone()

            if not row:
                return None

            total = int(row["chunk_count"])
            prev_read = int(row["chunks_read"])
            step = max(pages, int(math.ceil(total / 6.0))) if total > 6 else max(1, pages)
            new_read = min(total, prev_read + step)
            new_status = _compute_status(new_read, total)

            conn.execute(
                "UPDATE documents SET chunks_read = ?, status = ?, last_read_at = ? WHERE id = ?",
                (new_read, new_status, time.time(), row["id"]),
            )
            pct = int(round((new_read / total) * 100)) if total > 0 else 100
            return {
                "doc_id": int(row["id"]),
                "title": row["title"],
                "doc_type": row["doc_type"],
                "chunks": total,
                "chunks_read": new_read,
                "progress_pct": pct,
                "status": new_status,
                "just_finished": (prev_read < total and new_read >= total),
            }

    def list_documents(self, recording_safe: bool = False) -> List[Dict[str, Any]]:
        sql = """
            SELECT id, title, source_path, visibility, chunk_count, chunks_read, status,
                   ingested_at, last_read_at, file_hash, doc_type, file_format, page_count,
                   cover_path, visual_status, index_status, index_progress, error_msg, characters_json
            FROM documents
        """
        if recording_safe:
            sql += " WHERE visibility != 'private'"
        sql += " ORDER BY ingested_at DESC"
        with self._connect() as conn:
            rows = [dict(r) for r in conn.execute(sql).fetchall()]
        for r in rows:
            total = int(r["chunk_count"])
            read = int(r["chunks_read"])
            r["progress_pct"] = int(round((read / total) * 100)) if total > 0 else 0
            r["has_cover"] = bool(r.get("cover_path") and Path(str(r["cover_path"])).is_file())
            r["cover_url"] = f"/books/cover/{r['id']}" if r["has_cover"] else ""
            try:
                r["characters"] = json.loads(r.pop("characters_json", "[]") or "[]")
            except Exception:
                r["characters"] = []
        return rows

    def get_shelf_summary(self, recording_safe: bool = False) -> str:
        """Plain factual summary of books on Riko's shelf, format/type, progress, and honest vision notes."""
        docs = self.list_documents(recording_safe=recording_safe)
        if not docs:
            return ""
        lines: List[str] = []
        for d in docs[:16]:
            st = d["status"]
            pct = d["progress_pct"]
            kind = d.get("doc_type", "book")
            fmt = str(d.get("file_format", "")).upper()
            vstat = d.get("visual_status", "text_only")
            chars = d.get("characters", [])
            type_tag = f" ({kind}, {fmt})" if kind != "book" else f" ({fmt})" if fmt else ""
            vis_note = ""
            if vstat == "needs_vision_model":
                vis_note = " — note: artwork/pages need a local vision model to inspect visually"
            elif vstat == "ocr_only":
                vis_note = " — text extracted via OCR; artwork details need a vision model"
            char_note = f", characters: {', '.join(chars[:5])}" if chars else ""

            if st == "unread":
                lines.append(f'- "{d["title"]}"{type_tag} (on bookshelf, unread{vis_note})')
            elif st == "reading":
                lines.append(f'- "{d["title"]}"{type_tag} (reading, {pct}% through{char_note}{vis_note})')
            else:
                lines.append(f'- "{d["title"]}"{type_tag} (finished reading{char_note}{vis_note})')
        return "\n".join(lines)

    def search(
        self,
        query: str,
        limit: int = 4,
        recording_safe: bool = False,
        query_embedding: Optional[List[float]] = None,
    ) -> List[Dict[str, Any]]:
        """Searches ONLY passages Riko has ACTUALLY read so far (`c.chunk_index < d.chunks_read`)."""
        tokens = _tokenize(query)
        if not tokens:
            return []

        vis_filter = " AND d.visibility != 'private'" if recording_safe else ""
        read_filter = " AND c.chunk_index < d.chunks_read"
        candidates: Dict[int, Dict[str, Any]] = {}

        with self._connect() as conn:
            fts_terms = " OR ".join(f'"{t}"' for t in tokens[:10])
            try:
                rows = conn.execute(
                    f"""
                    SELECT c.id, c.doc_id, c.content, c.chapter, c.page_number, c.chunk_type,
                           c.embedding_json, d.title, d.doc_type, d.visibility,
                           bm25(chunks_fts) AS bm25_score
                    FROM chunks_fts
                    JOIN chunks c ON chunks_fts.rowid = c.id
                    JOIN documents d ON c.doc_id = d.id
                    WHERE chunks_fts MATCH ?{vis_filter}{read_filter}
                    ORDER BY bm25_score
                    LIMIT 24
                    """,
                    (fts_terms,),
                ).fetchall()
                for r in rows:
                    candidates[r["id"]] = {
                        "id": r["id"],
                        "doc_id": r["doc_id"],
                        "title": r["title"],
                        "doc_type": r["doc_type"],
                        "chapter": r["chapter"],
                        "page_number": r["page_number"],
                        "chunk_type": r["chunk_type"],
                        "content": r["content"],
                        "embedding_json": r["embedding_json"],
                        "score": max(0.1, -float(r["bm25_score"])) + 1.0,
                    }
            except sqlite3.OperationalError:
                pass

            title_rows = conn.execute(
                f"""
                SELECT c.id, c.doc_id, c.content, c.chapter, c.page_number, c.chunk_type,
                       c.embedding_json, d.title, d.doc_type, d.visibility
                FROM chunks c
                JOIN documents d ON c.doc_id = d.id
                WHERE 1=1{vis_filter}{read_filter}
                ORDER BY d.ingested_at DESC, c.chunk_index ASC
                LIMIT 80
                """
            ).fetchall()
            token_set = set(tokens)
            for r in title_rows:
                title_tokens = set(_tokenize(r["title"]))
                title_hits = len(token_set & title_tokens)
                if title_hits > 0:
                    entry = candidates.setdefault(
                        r["id"],
                        {
                            "id": r["id"],
                            "doc_id": r["doc_id"],
                            "title": r["title"],
                            "doc_type": r["doc_type"],
                            "chapter": r["chapter"],
                            "page_number": r["page_number"],
                            "chunk_type": r["chunk_type"],
                            "content": r["content"],
                            "embedding_json": r["embedding_json"],
                            "score": 0.0,
                        },
                    )
                    entry["score"] += title_hits * 2.2

            if not candidates:
                return []

            # Attach original visual page reference when available
            results = list(candidates.values())
            if query_embedding:
                for item in results:
                    if item.get("embedding_json"):
                        try:
                            vec = json.loads(item["embedding_json"])
                            item["score"] += _cosine(query_embedding, vec) * 4.0
                        except Exception:
                            pass

            results.sort(key=lambda x: x["score"], reverse=True)
            top = results[:limit]
            out: List[Dict[str, Any]] = []
            for r in top:
                page_ref = ""
                if r.get("chunk_type") in ("visual", "manga_page"):
                    p_row = conn.execute(
                        "SELECT image_path FROM book_pages WHERE doc_id = ? AND page_number = ? LIMIT 1",
                        (r["doc_id"], r["page_number"]),
                    ).fetchone()
                    if p_row:
                        page_ref = str(p_row["image_path"])
                out.append({
                    "title": r["title"],
                    "doc_type": r.get("doc_type", "book"),
                    "chapter": r.get("chapter", ""),
                    "page_number": int(r.get("page_number", 1)),
                    "chunk_type": r.get("chunk_type", "text"),
                    "image_path": page_ref,
                    "content": r["content"],
                    "score": round(r["score"], 3),
                })
            return out

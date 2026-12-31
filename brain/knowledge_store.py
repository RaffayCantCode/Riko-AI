"""Phase 5 (Upgraded): Living Bookshelf & Gradual Autonomous Reading RAG Store.

- Automatically scans the repo's `books/` folder for `.pdf`, `.txt`, `.md` files.
- New books start UNREAD (`chunks_read = 0`, `status = 'unread'`) and appear on Riko's bookshelf.
- Riko only knows passages he has ACTUALLY read so far (`chunk_index < chunks_read`).
- When Riko autonomously sits down and reads in his room, `advance_reading()` progresses
  him naturally from `unread` -> `reading` (e.g. 25%, 50%, 75%) -> `finished` (100%).
- Strictly enforces `visibility != 'private'` during Recording/Safe Mode.
"""

from contextlib import contextmanager
from pathlib import Path
import json
import math
import re
import shutil
import sqlite3
import time
from typing import Any, Dict, Iterator, List, Optional

from brain.user_paths import USER_BOOKS_DIR, USER_DATA_DIR, ensure_user_dirs

ensure_user_dirs()
BOOKS_DIR = USER_BOOKS_DIR
DEFAULT_KB_PATH = USER_DATA_DIR / "knowledge.db"

SUPPORTED_EXTENSIONS = {".txt", ".md", ".markdown", ".pdf"}
IGNORED_FILENAMES = {"readme.md", "readme.txt"}


def extract_document_text(file_path: Path) -> str:
    ext = file_path.suffix.lower()
    if ext == ".pdf":
        from pypdf import PdfReader
        reader = PdfReader(str(file_path))
        pages = [page.extract_text() or "" for page in reader.pages]
        return "\n\n".join(p.strip() for p in pages if p.strip())
    return file_path.read_text(encoding="utf-8", errors="replace")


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
    def __init__(self, db_path: Path = DEFAULT_KB_PATH, books_dir: Path = BOOKS_DIR) -> None:
        self.db_path = db_path
        self.books_dir = books_dir
        self.db_path.parent.mkdir(parents=True, exist_ok=True)
        self.books_dir.mkdir(parents=True, exist_ok=True)
        self._init_schema()

    @contextmanager
    def _connect(self) -> Iterator[sqlite3.Connection]:
        conn = sqlite3.connect(str(self.db_path))
        conn.row_factory = sqlite3.Row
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
            # Safe migration if upgrading an earlier Phase 5 DB
            cols = {r["name"] for r in conn.execute("PRAGMA table_info(documents)").fetchall()}
            if "chunks_read" not in cols:
                conn.execute("ALTER TABLE documents ADD COLUMN chunks_read INTEGER NOT NULL DEFAULT 0")
            if "status" not in cols:
                conn.execute("ALTER TABLE documents ADD COLUMN status TEXT NOT NULL DEFAULT 'unread'")
            if "last_read_at" not in cols:
                conn.execute("ALTER TABLE documents ADD COLUMN last_read_at REAL DEFAULT NULL")

    def sync_books_folder(self) -> List[Dict[str, Any]]:
        """Scans `books/` and registers any new books as UNREAD on Riko's bookshelf."""
        newly_added: List[Dict[str, Any]] = []
        if not self.books_dir.exists():
            return newly_added

        with self._connect() as conn:
            existing_paths = {
                r["source_path"] for r in conn.execute("SELECT source_path FROM documents").fetchall()
            }

        for item in sorted(self.books_dir.iterdir()):
            if not item.is_file():
                continue
            if item.name.lower() in IGNORED_FILENAMES:
                continue
            if item.suffix.lower() not in SUPPORTED_EXTENSIONS:
                continue
            resolved = str(item.resolve())
            if resolved in existing_paths:
                continue
            try:
                vis = "private" if item.stem.lower().startswith("private_") else "public"
                res = self.ingest_file(item, visibility=vis, copy_to_books_dir=False)
                newly_added.append(res)
            except Exception:
                continue
        return newly_added

    def ingest_file(
        self,
        file_path: Path,
        title: Optional[str] = None,
        visibility: str = "public",
        copy_to_books_dir: bool = True,
    ) -> Dict[str, Any]:
        """Adds a book to Riko's bookshelf as UNREAD (chunks_read = 0)."""
        path = Path(file_path)
        if not path.exists() or not path.is_file():
            raise FileNotFoundError(f"File not found: {path}")
        if path.suffix.lower() not in SUPPORTED_EXTENSIONS:
            raise ValueError(f"Unsupported file type: {path.suffix} (use .pdf, .txt, or .md)")

        # Copy dragged-in external files into books/ so everything lives cleanly in one place
        if copy_to_books_dir:
            try:
                dest = self.books_dir / path.name
                if path.resolve() != dest.resolve():
                    shutil.copy2(str(path), str(dest))
                    path = dest
            except Exception:
                pass

        raw_text = extract_document_text(path)
        chunks = chunk_text(raw_text)
        if not chunks:
            raise ValueError("Document had no readable text")

        doc_title = (title or path.stem.replace("_", " ").replace("-", " ")).strip()
        vis = "private" if visibility == "private" else "public"
        resolved_str = str(path.resolve())

        with self._connect() as conn:
            old = conn.execute(
                "SELECT id, chunks_read FROM documents WHERE source_path = ?",
                (resolved_str,),
            ).fetchone()
            preserved_read = 0
            if old:
                preserved_read = min(int(old["chunks_read"]), len(chunks))
                conn.execute("DELETE FROM chunks WHERE doc_id = ?", (old["id"],))
                conn.execute("DELETE FROM documents WHERE id = ?", (old["id"],))

            status = _compute_status(preserved_read, len(chunks))
            cur = conn.execute(
                """
                INSERT INTO documents (title, source_path, visibility, chunk_count, chunks_read, status, ingested_at)
                VALUES (?, ?, ?, ?, ?, ?, ?)
                """,
                (doc_title, resolved_str, vis, len(chunks), preserved_read, status, time.time()),
            )
            doc_id = int(cur.lastrowid)

            for idx, ch in enumerate(chunks):
                conn.execute(
                    "INSERT INTO chunks (doc_id, chunk_index, content) VALUES (?, ?, ?)",
                    (doc_id, idx, ch),
                )

        pct = int(round((preserved_read / len(chunks)) * 100)) if chunks else 0
        return {
            "doc_id": doc_id,
            "title": doc_title,
            "chunks": len(chunks),
            "chunks_read": preserved_read,
            "progress_pct": pct,
            "status": status,
            "visibility": vis,
        }

    def advance_reading(self, doc_id: Optional[int] = None, pages: int = 1) -> Optional[Dict[str, Any]]:
        """Advances Riko's real reading progress on an in-progress or unread book."""
        with self._connect() as conn:
            if doc_id is not None:
                row = conn.execute("SELECT * FROM documents WHERE id = ?", (doc_id,)).fetchone()
            else:
                # Prefer continuing a book he's already partway through, else pick the newest unread book
                row = conn.execute(
                    """
                    SELECT * FROM documents
                    WHERE status IN ('reading', 'unread')
                    ORDER BY CASE WHEN status = 'reading' THEN 0 ELSE 1 END, ingested_at DESC
                    LIMIT 1
                    """
                ).fetchone()

            if not row:
                return None

            total = int(row["chunk_count"])
            prev_read = int(row["chunks_read"])
            # Advance proportionally for huge books so a 200-chunk PDF doesn't take 5 hours,
            # while still feeling genuinely gradual (typically ~4-8 reading ticks to finish!)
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
                "chunks": total,
                "chunks_read": new_read,
                "progress_pct": pct,
                "status": new_status,
                "just_finished": (prev_read < total and new_read >= total),
            }

    def list_documents(self, recording_safe: bool = False) -> List[Dict[str, Any]]:
        sql = """
            SELECT id, title, source_path, visibility, chunk_count, chunks_read, status, ingested_at, last_read_at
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
        return rows

    def get_shelf_summary(self, recording_safe: bool = False) -> str:
        """Plain factual summary of what books are on Riko's shelf & how far he has read each."""
        docs = self.list_documents(recording_safe=recording_safe)
        if not docs:
            return ""
        lines: List[str] = []
        for d in docs[:10]:
            st = d["status"]
            pct = d["progress_pct"]
            if st == "unread":
                lines.append(f'- "{d["title"]}" (sitting on your bookshelf, haven\'t started reading it yet)')
            elif st == "reading":
                lines.append(f'- "{d["title"]}" (currently reading it, about {pct}% through)')
            else:
                lines.append(f'- "{d["title"]}" (finished reading it)')
        return "\n".join(lines)

    def search(
        self,
        query: str,
        limit: int = 3,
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
                    SELECT c.id, c.content, c.embedding_json, d.title, d.visibility, bm25(chunks_fts) AS bm25_score
                    FROM chunks_fts
                    JOIN chunks c ON chunks_fts.rowid = c.id
                    JOIN documents d ON c.doc_id = d.id
                    WHERE chunks_fts MATCH ?{vis_filter}{read_filter}
                    ORDER BY bm25_score
                    LIMIT 20
                    """,
                    (fts_terms,),
                ).fetchall()
                for r in rows:
                    candidates[r["id"]] = {
                        "id": r["id"],
                        "title": r["title"],
                        "content": r["content"],
                        "embedding_json": r["embedding_json"],
                        "score": max(0.1, -float(r["bm25_score"])) + 1.0,
                    }
            except sqlite3.OperationalError:
                pass

            title_rows = conn.execute(
                f"""
                SELECT c.id, c.content, c.embedding_json, d.title, d.visibility
                FROM chunks c
                JOIN documents d ON c.doc_id = d.id
                WHERE 1=1{vis_filter}{read_filter}
                ORDER BY d.ingested_at DESC, c.chunk_index ASC
                LIMIT 60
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
                            "title": r["title"],
                            "content": r["content"],
                            "embedding_json": r["embedding_json"],
                            "score": 0.0,
                        },
                    )
                    entry["score"] += title_hits * 2.2

        if not candidates:
            return []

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
        return [
            {"title": r["title"], "content": r["content"], "score": round(r["score"], 3)}
            for r in results[:limit]
        ]

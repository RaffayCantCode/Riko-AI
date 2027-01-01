"""Phase 4: Persistent SQLite Memory, State & Hard Privacy Store.

Stores conversations, long-term episodic memories, and companion internal state
locally in brain/data/riko_memory.db so Riko persists across restarts & episodes.

Privacy guarantee: when `recording_safe=True`, every SQL query strictly filters
`visibility != 'private'` at the database layer.
"""

from contextlib import contextmanager
from datetime import date
from pathlib import Path
import json
import re
import sqlite3
import time
from typing import Any, Dict, Iterator, List, Optional

from brain.user_paths import USER_DATA_DIR, ensure_user_dirs

ensure_user_dirs()
DEFAULT_DB_PATH = USER_DATA_DIR / "memory.db"


class MemoryStore:
    def __init__(self, db_path: Path = DEFAULT_DB_PATH) -> None:
        self.db_path = db_path
        self.db_path.parent.mkdir(parents=True, exist_ok=True)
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
                CREATE TABLE IF NOT EXISTS conversations (
                    id INTEGER PRIMARY KEY AUTOINCREMENT,
                    ts REAL NOT NULL,
                    role TEXT NOT NULL,
                    content TEXT NOT NULL,
                    emotion TEXT DEFAULT 'talk',
                    activity TEXT DEFAULT '',
                    visibility TEXT NOT NULL DEFAULT 'public'
                );

                CREATE TABLE IF NOT EXISTS memories (
                    id INTEGER PRIMARY KEY AUTOINCREMENT,
                    ts REAL NOT NULL,
                    content TEXT NOT NULL,
                    category TEXT NOT NULL DEFAULT 'general',
                    importance INTEGER NOT NULL DEFAULT 3,
                    visibility TEXT NOT NULL DEFAULT 'public'
                );

                CREATE TABLE IF NOT EXISTS companion_state (
                    key TEXT PRIMARY KEY,
                    value_json TEXT NOT NULL,
                    updated_at REAL NOT NULL
                );

                CREATE INDEX IF NOT EXISTS idx_conv_vis_ts ON conversations(visibility, ts);
                CREATE INDEX IF NOT EXISTS idx_mem_vis_imp ON memories(visibility, importance, ts);
                """
            )

    def add_message(
        self,
        role: str,
        content: str,
        emotion: str = "talk",
        activity: str = "",
        visibility: str = "public",
    ) -> int:
        vis = "private" if visibility == "private" else "public"
        with self._connect() as conn:
            cur = conn.execute(
                "INSERT INTO conversations (ts, role, content, emotion, activity, visibility) VALUES (?, ?, ?, ?, ?, ?)",
                (time.time(), role, content, emotion, activity, vis),
            )
            return int(cur.lastrowid)

    def get_recent_messages(self, limit: int = 16, recording_safe: bool = False) -> List[Dict[str, str]]:
        query = "SELECT role, content FROM conversations"
        params: List[Any] = []
        if recording_safe:
            query += " WHERE visibility != 'private'"
        query += " ORDER BY id DESC LIMIT ?"
        params.append(limit)

        with self._connect() as conn:
            rows = conn.execute(query, params).fetchall()
        # Return oldest -> newest
        return [{"role": r["role"], "content": r["content"]} for r in reversed(rows)]

    def search_past_conversations(
        self,
        query_text: str,
        skip_recent_count: int = 24,
        limit: int = 4,
        recording_safe: bool = False,
    ) -> List[str]:
        """Recalls older conversation snippets matching the current topic so Riko doesn't forget earlier chats."""
        stop = {"what", "that", "this", "with", "from", "have", "about", "just", "like", "know", "your", "they", "them", "when", "were", "been", "really", "think", "yeah", "okay"}
        tokens = {
            t for t in re.findall(r"[a-zA-Z0-9']+", query_text.lower())
            if len(t) >= 3 and t not in stop
        }
        if not tokens:
            return []

        vis_clause = " WHERE visibility != 'private'" if recording_safe else ""
        with self._connect() as conn:
            rows = conn.execute(
                f"SELECT id, role, content FROM conversations{vis_clause} ORDER BY id DESC LIMIT 260"
            ).fetchall()

        older = rows[skip_recent_count:]
        if not older:
            return []

        scored = []
        for r in older:
            content = str(r["content"])
            c_tokens = set(re.findall(r"[a-zA-Z0-9']+", content.lower()))
            hits = len(tokens & c_tokens)
            if hits >= 1:
                scored.append((hits, int(r["id"]), str(r["role"]), content))

        scored.sort(key=lambda x: (x[0], x[1]), reverse=True)
        out: List[str] = []
        for _hits, _cid, role, content in scored[:limit]:
            speaker = "Friend" if role == "user" else "You"
            snippet = content.strip().replace("\n", " ")[:180]
            out.append(f"{speaker}: {snippet}")
        return out

    def add_memory(
        self,
        content: str,
        category: str = "experience",
        importance: int = 3,
        visibility: str = "public",
    ) -> int:
        cleaned = content.strip()
        if not cleaned:
            return -1
        vis = "private" if visibility == "private" else "public"
        with self._connect() as conn:
            # Avoid exact duplicate memories
            existing = conn.execute(
                "SELECT id FROM memories WHERE lower(content) = lower(?) LIMIT 1",
                (cleaned,),
            ).fetchone()
            if existing:
                return int(existing["id"])
            cur = conn.execute(
                "INSERT INTO memories (ts, content, category, importance, visibility) VALUES (?, ?, ?, ?, ?)",
                (time.time(), cleaned, category, max(1, min(5, int(importance))), vis),
            )
            return int(cur.lastrowid)

    def get_relevant_memories(
        self,
        query_text: str = "",
        limit: int = 8,
        recording_safe: bool = False,
    ) -> List[Dict[str, Any]]:
        """Retrieves long-term memories ranked by keyword overlap + importance + recency."""
        sql = "SELECT id, ts, content, category, importance, visibility FROM memories"
        if recording_safe:
            sql += " WHERE visibility != 'private'"
        sql += " ORDER BY importance DESC, ts DESC LIMIT 80"

        with self._connect() as conn:
            rows = [dict(r) for r in conn.execute(sql).fetchall()]

        if not rows:
            return []

        tokens = {t for t in re.findall(r"[a-zA-Z0-9']+", query_text.lower()) if len(t) >= 3}

        def rank(row: Dict[str, Any]) -> float:
            content_tokens = set(re.findall(r"[a-zA-Z0-9']+", row["content"].lower()))
            overlap = len(tokens & content_tokens)
            recency_bonus = 0.35 if (time.time() - float(row["ts"])) < 86400 else 0.0
            return overlap * 2.8 + float(row["importance"]) * 0.65 + recency_bonus

        rows.sort(key=rank, reverse=True)
        return rows[:limit]

    def set_state(self, key: str, value: Any) -> None:
        with self._connect() as conn:
            conn.execute(
                """
                INSERT INTO companion_state (key, value_json, updated_at)
                VALUES (?, ?, ?)
                ON CONFLICT(key) DO UPDATE SET value_json = excluded.value_json, updated_at = excluded.updated_at
                """,
                (key, json.dumps(value), time.time()),
            )

    def get_state(self, key: str, default: Any = None) -> Any:
        with self._connect() as conn:
            row = conn.execute(
                "SELECT value_json FROM companion_state WHERE key = ?",
                (key,),
            ).fetchone()
        if not row:
            return default
        try:
            return json.loads(row["value_json"])
        except Exception:
            return default

    def get_all_state(self) -> Dict[str, Any]:
        with self._connect() as conn:
            rows = conn.execute("SELECT key, value_json FROM companion_state").fetchall()
        out: Dict[str, Any] = {}
        for r in rows:
            try:
                out[r["key"]] = json.loads(r["value_json"])
            except Exception:
                out[r["key"]] = r["value_json"]
        return out

    def get_day_info(self) -> Dict[str, Any]:
        """Tracks real calendar days since the user first met Riko (updates every day automatically)."""
        today = date.today()
        first_str = self.get_state("first_met_date", None)
        if not first_str:
            first_str = today.isoformat()
            self.set_state("first_met_date", first_str)
        try:
            first_date = date.fromisoformat(str(first_str))
        except ValueError:
            first_date = today
            self.set_state("first_met_date", today.isoformat())
        day_num = max(1, (today - first_date).days + 1)
        return {
            "day_number": day_num,
            "first_met_date": first_date.isoformat(),
            "today_date": today.isoformat(),
        }

    def stats(self, recording_safe: bool = False) -> Dict[str, int]:
        vis_clause = " WHERE visibility != 'private'" if recording_safe else ""
        with self._connect() as conn:
            convs = conn.execute(f"SELECT COUNT(*) FROM conversations{vis_clause}").fetchone()[0]
            mems = conn.execute(f"SELECT COUNT(*) FROM memories{vis_clause}").fetchone()[0]
        return {"conversations": int(convs), "memories": int(mems)}

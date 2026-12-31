"""Local FastAPI server for Riko's AI brain (Phases 2 + 4).

- Freeform, unscripted responses from the local Ollama model.
- Persistent SQLite conversation history, long-term episodic memories, and companion state.
- Hard database-level privacy filtering when `recording_safe=True`.
"""

import asyncio
from contextlib import asynccontextmanager
from pathlib import Path
from typing import Any, Dict, List
from fastapi import FastAPI, HTTPException
from pydantic import BaseModel

from brain.config import config
from brain.model_setup import bundled_setup
from brain.user_paths import USER_BOOKS_DIR, USER_CONFIG_PATH, USER_ROOT
from brain.knowledge_store import KnowledgeStore
from brain.llm_adapter import OllamaAdapter
from brain.memory_store import MemoryStore
from brain.personality import (
    build_memory_extraction_prompt,
    build_system_prompt,
)
from brain.updater import UpdateManager
from brain.version import APP_VERSION

llm = OllamaAdapter(base_url=config.ollama_url, model_name=config.model_name)
model_setup = bundled_setup(config.model_name, config.ollama_url)
store = MemoryStore()
kb = KnowledgeStore()
updater = UpdateManager()


async def _delayed_update_check() -> None:
    await asyncio.sleep(3.5)
    await updater.check_and_stage(auto_download=True)


@asynccontextmanager
async def lifespan(_app: FastAPI):
    asyncio.create_task(_delayed_update_check())
    setup_task: asyncio.Task | None = None
    if model_setup:
        async def _setup_then_warm() -> None:
            await model_setup.install()
            if model_setup.state == "ready":
                await llm.warmup()
        setup_task = asyncio.create_task(_setup_then_warm())
    else:
        asyncio.create_task(llm.warmup())
    try:
        yield
    finally:
        if setup_task and not setup_task.done():
            setup_task.cancel()
            try:
                await setup_task
            except asyncio.CancelledError:
                pass
        if model_setup and model_setup.state != "ready":
            model_setup.cleanup_incomplete()


app = FastAPI(title="Riko Brain Service", version=APP_VERSION, lifespan=lifespan)


class ChatRequest(BaseModel):
    message: str
    activity: str = ""
    room_context: str = ""
    recording_safe: bool = False
    is_private: bool = False


class ChatResponse(BaseModel):
    reply: str
    emotion: str
    model: str
    ollama_connected: bool


class StatePayload(BaseModel):
    state: Dict[str, Any]


class BookIngestRequest(BaseModel):
    file_path: str
    title: str = ""
    is_private: bool = False


class UpdateApplyRequest(BaseModel):
    app_dir: str
    app_pid: int


async def _extract_memory_bg(user_text: str, reply: str, visibility: str) -> None:
    """Runs quietly after a reply so Riko learns about his friend and grows from what they teach him."""
    try:
        raw = await llm.chat(
            build_memory_extraction_prompt(user_text, reply),
            options={"temperature": 0.2, "num_predict": 56, "stop": ["\n"]},
        )
        cleaned = raw.strip().strip('"').strip("'")
        upper = cleaned.upper()
        if not cleaned or upper == "NONE" or upper.startswith("NONE"):
            return
        category = "friend"
        importance = 3
        if upper.startswith("LEARNED:"):
            category = "learned"
            importance = 4
            cleaned = cleaned[len("LEARNED:"):].strip()
        elif upper.startswith("FRIEND:"):
            category = "friend"
            importance = 4
            cleaned = cleaned[len("FRIEND:"):].strip()
        if cleaned and len(cleaned) >= 6:
            store.add_memory(content=cleaned, category=category, importance=importance, visibility=visibility)
    except Exception:
        pass


@app.post("/model/retry")
async def retry_setup() -> dict:
    if model_setup and model_setup.state == "error":
        asyncio.create_task(model_setup.install())
    return {"status": "ok"}


@app.get("/health")
async def health() -> Dict[str, object]:
    connected, models = await llm.check_health()
    active_model = config.model_name
    return {
        "status": "ok",
        "version": APP_VERSION,
        "companion": config.companion_name,
        "ollama_connected": connected,
        "model": active_model,
        "available_models": models,
        "setup": model_setup.snapshot() if model_setup else {"state": "ready"},
        "day_info": store.get_day_info(),
        "update": updater.snapshot(),
        "user_dir": str(USER_ROOT),
        "books_dir": str(USER_BOOKS_DIR),
        "config_path": str(USER_CONFIG_PATH),
        "stats": store.stats(recording_safe=False),
    }


@app.get("/update/status")
async def update_status() -> Dict[str, Any]:
    return updater.snapshot()


@app.post("/update/apply")
async def update_apply(req: UpdateApplyRequest) -> Dict[str, Any]:
    ok, msg = updater.launch_apply_helper(req.app_dir, req.app_pid)
    if not ok:
        raise HTTPException(status_code=400, detail=msg)
    return {"status": "restarting", "message": msg}


@app.get("/state")
async def get_state() -> Dict[str, Any]:
    return {
        "state": store.get_all_state(),
        "day_info": store.get_day_info(),
    }


@app.post("/state")
async def update_state(payload: StatePayload) -> Dict[str, str]:
    for key, val in payload.state.items():
        store.set_state(key, val)
    return {"status": "saved"}


@app.get("/memories")
async def list_memories(recording_safe: bool = False, limit: int = 20) -> Dict[str, Any]:
    return {"memories": store.get_relevant_memories("", limit=limit, recording_safe=recording_safe)}


@app.get("/books")
async def list_books(recording_safe: bool = False) -> Dict[str, Any]:
    await asyncio.to_thread(kb.sync_books_folder)
    return {
        "books_dir": str(kb.books_dir),
        "books": kb.list_documents(recording_safe=recording_safe),
    }


@app.post("/books/read_tick")
async def read_tick() -> Dict[str, Any]:
    """Called quietly while Riko sits & reads in his room so he progresses through a book naturally."""
    await asyncio.to_thread(kb.sync_books_folder)
    progress = await asyncio.to_thread(kb.advance_reading, None, 1)
    if not progress:
        return {"status": "idle", "book": None}
    if progress.get("just_finished"):
        store.add_memory(
            content=f"Finished reading '{progress['title']}'",
            category="book",
            importance=4,
            visibility="public",
        )
    return {"status": "reading", "book": progress}


@app.post("/books/ingest")
async def ingest_book(req: BookIngestRequest) -> Dict[str, Any]:
    vis = "private" if req.is_private else "public"
    try:
        result = await asyncio.to_thread(
            kb.ingest_file,
            Path(req.file_path),
            req.title or None,
            vis,
            True,
        )
        return {"status": "ok", **result}
    except (FileNotFoundError, ValueError) as exc:
        raise HTTPException(status_code=400, detail=str(exc))
    except Exception as exc:
        raise HTTPException(status_code=500, detail=f"Failed to read document: {exc}")


@app.post("/chat", response_model=ChatResponse)
async def chat(req: ChatRequest) -> ChatResponse:
    user_text = req.message.strip()
    if not user_text:
        raise HTTPException(status_code=400, detail="Empty message")

    if model_setup and model_setup.state != "ready":
        raise HTTPException(status_code=503, detail="First-time model setup is still in progress.")
    connected, models = await llm.check_health()
    if not connected:
        raise HTTPException(status_code=503, detail="Local model server is unavailable")
    installed_tags = {tag.casefold() for tag in models}
    requested_tag = config.model_name.casefold()
    if not installed_tags.intersection({requested_tag, f"{requested_tag}:latest"}):
        raise HTTPException(
            status_code=503,
            detail=f"Model {config.model_name} is missing. Check your model tag or restore the complete Riko ZIP.",
        )

    # Enforce hard DB-level privacy filtering whenever recording_safe is enabled
    recent = store.get_recent_messages(
        limit=config.max_history_turns * 2,
        recording_safe=req.recording_safe,
    )
    memories = store.get_relevant_memories(
        query_text=user_text,
        limit=6,
        recording_safe=req.recording_safe,
    )
    # Sync books/ folder before replying so newly placed PDFs appear immediately as unread
    await asyncio.to_thread(kb.sync_books_folder)
    bookshelf_summary = kb.get_shelf_summary(recording_safe=req.recording_safe)
    book_passages = kb.search(
        query=user_text,
        limit=3,
        recording_safe=req.recording_safe,
    )

    day_info = store.get_day_info()
    enriched_room_ctx = f"Today is Day {day_info['day_number']} since you and your friend first met. {req.room_context}".strip()

    is_first_meeting = len(recent) == 0 and len(memories) == 0
    system_msg = {
        "role": "system",
        "content": build_system_prompt(
            req.activity,
            enriched_room_ctx,
            memories,
            book_passages,
            bookshelf_summary,
            companion_name=config.companion_name,
            personality_note=config.personality_note,
            is_first_meeting=is_first_meeting,
        ),
    }
    messages = [system_msg] + recent + [{"role": "user", "content": user_text}]

    try:
        # Single local inference call on the critical path (no blocking 2nd round-trip!)
        reply = await llm.chat(messages)
        active_model = await llm.resolve_model()

        # Subtle expressive animation chosen without blocking the reply
        emotion = "talk"
        if "?" in reply:
            emotion = "curious"
        elif "!" in reply:
            emotion = "happy"

        # Chats marked private stay private; chats during recording_safe stay public
        vis = "private" if (req.is_private and not req.recording_safe) else "public"
        store.add_message("user", user_text, emotion="talk", activity=req.activity, visibility=vis)
        store.add_message("assistant", reply, emotion=emotion, activity=req.activity, visibility=vis)

        # Quietly extract any lasting memory in the background without slowing the reply
        asyncio.create_task(_extract_memory_bg(user_text, reply, vis))

        return ChatResponse(
            reply=reply,
            emotion=emotion,
            model=active_model,
            ollama_connected=True,
        )
    except HTTPException:
        raise
    except Exception as exc:
        raise HTTPException(status_code=502, detail=f"LLM error ({type(exc).__name__}): {exc}")

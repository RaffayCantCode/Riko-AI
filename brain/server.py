"""Local FastAPI server for Riko's AI brain (Phases 2 + 4).

- Freeform, unscripted responses from the local Ollama model.
- Persistent SQLite conversation history, long-term episodic memories, and companion state.
- Hard database-level privacy filtering when `recording_safe=True`.
"""

import asyncio
from contextlib import asynccontextmanager
from pathlib import Path
import time
from typing import Any, Dict, List
from fastapi import FastAPI, HTTPException
from fastapi.responses import FileResponse
from pydantic import BaseModel

from brain.book_watcher import BookWatcher
from brain.config import config
from brain.download_config import available_providers_info
from brain.launcher import SetupManager
from brain.model_setup import bundled_setup
from brain.user_paths import USER_BOOKS_DIR, USER_CONFIG_PATH, USER_ROOT
from brain.knowledge_store import KnowledgeStore
from brain.llm_adapter import OllamaAdapter
from brain.memory_store import MemoryStore
from brain.mood_engine import MoodEngine
from brain.personality import (
    build_book_delivery_reaction_prompt,
    build_memory_extraction_prompt,
    build_physical_reaction_prompt,
    build_system_prompt,
)
from brain.updater import UpdateManager
from brain.version import APP_VERSION, WHATS_NEW
from brain.vision_pipeline import detect_vision_capabilities

llm = OllamaAdapter(base_url=config.ollama_url, model_name=config.model_name)
model_setup = bundled_setup(config.model_name, config.ollama_url)
store = MemoryStore()
mood_engine = MoodEngine(store)
kb = KnowledgeStore()
updater = UpdateManager()
book_watcher = BookWatcher(
    kb=kb,
    get_ollama_url=lambda: llm.base_url,
    get_active_model=lambda: llm.model_name,
    get_vision_model=lambda: config.vision_model,
)
_last_interact_react_ts: float = 0.0
INTERACT_REACT_COOLDOWN_SEC: float = 14.0


setup = SetupManager(llm, model_setup, store, updater)


@asynccontextmanager
async def lifespan(_app: FastAPI):
    setup.boot()
    book_watcher.start()
    try:
        yield
    finally:
        await book_watcher.stop()
        await setup.close()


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


class SelectModelRequest(BaseModel):
    file_path: str


class DownloadSettingsPayload(BaseModel):
    provider: str | None = None
    speed_limit_kbps: int | None = None
    max_connections: int | None = None
    max_retries: int | None = None
    auto_resume: bool | None = None
    download_optional_updates: bool | None = None


class BookReactRequest(BaseModel):
    title: str = ""
    doc_type: str = "book"
    file_format: str = "pdf"
    already_reading: bool = False
    is_stack: bool = False


class PhysicalInteractRequest(BaseModel):
    interaction: str = "picked_up"  # picked_up | thrown | gentle_drop
    prev_activity: str = ""
    energy: float = 0.7
    was_dizzy: bool = False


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
    return setup.retry()


@app.post("/launcher/start")
async def enter_room() -> dict:
    return setup.start()


@app.post("/launcher/cancel")
async def cancel_download() -> dict:
    return setup.cancel()


@app.post("/launcher/retry")
async def retry_download() -> dict:
    return setup.retry()


@app.get("/launcher/download-settings")
async def get_download_settings() -> dict:
    return {
        "prefs": setup.prefs.to_dict(),
        "providers": available_providers_info(),
    }


@app.post("/launcher/download-settings")
async def set_download_settings(payload: DownloadSettingsPayload) -> dict:
    updates = {k: v for k, v in payload.model_dump().items() if v is not None}
    return setup.update_download_settings(updates)


@app.post("/launcher/select-model")
async def select_manual_model(req: SelectModelRequest) -> dict:
    return await setup.select_manual_model(req.file_path)


@app.post("/launcher/check")
async def check_updates() -> dict:
    asyncio.create_task(updater.check_and_stage(auto_download=False))
    return updater.snapshot()


@app.post("/launcher/update")
async def stage_update() -> dict:
    if updater.status in ("available", "error"):
        asyncio.create_task(updater.download_update())
    return updater.snapshot()


@app.get("/health")
async def health() -> Dict[str, object]:
    connected, models = await llm.check_health()
    active_model = config.model_name
    return {
        "status": "ok",
        "version": APP_VERSION,
        "changelog": {"version": APP_VERSION, "notes": WHATS_NEW},
        "companion": config.companion_name,
        "mood": mood_engine.snapshot(),
        "ollama_connected": connected,
        "model": active_model,
        "available_models": models,
        "setup": setup.snapshot(),
        "launcher": setup.profile(),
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
    if isinstance(payload.state.get("needs"), dict):
        mood_engine.on_needs_update(payload.state["needs"])
    if payload.state.get("room_saved"):
        setup.has_save = True
    return {"status": "saved"}


@app.get("/memories")
async def list_memories(recording_safe: bool = False, limit: int = 20) -> Dict[str, Any]:
    return {"memories": store.get_relevant_memories("", limit=limit, recording_safe=recording_safe)}


@app.get("/books")
async def list_books(recording_safe: bool = False) -> Dict[str, Any]:
    docs = kb.list_documents(recording_safe=recording_safe)
    caps = await detect_vision_capabilities(llm.base_url, llm.model_name, config.vision_model)
    return {
        "books_dir": str(kb.books_dir),
        "books": docs,
        "indexing_jobs": book_watcher.active_jobs_snapshot(),
        "pending_deliveries": len(book_watcher._pending_deliveries),
        "vision_capabilities": caps,
    }


@app.get("/books/capabilities")
async def book_capabilities() -> Dict[str, Any]:
    return await detect_vision_capabilities(llm.base_url, llm.model_name, config.vision_model)


@app.get("/books/cover/{doc_id}")
async def book_cover(doc_id: int):
    cover = kb.get_cover_path(doc_id)
    if not cover or not cover.is_file():
        raise HTTPException(status_code=404, detail="Cover thumbnail not available")
    return FileResponse(str(cover), media_type="image/png")


@app.get("/books/deliveries")
async def pop_book_deliveries() -> Dict[str, Any]:
    return {"deliveries": book_watcher.pop_deliveries()}


@app.post("/books/react")
async def react_to_book_delivery(req: BookReactRequest) -> Dict[str, Any]:
    """Generates a natural, varied AI reaction when Riko unboxes a newly delivered book at the door."""
    mood_engine.on_book_delivered(req.title)
    shelf_count = len(kb.list_documents(recording_safe=False))
    connected, _models = await llm.check_health()
    if not connected or (model_setup and model_setup.state != "ready"):
        return {"reply": "", "emotion": "happy", "generated": False}

    messages = build_book_delivery_reaction_prompt(
        title=req.title,
        doc_type=req.doc_type,
        file_format=req.file_format,
        shelf_count=shelf_count,
        already_reading=req.already_reading,
        companion_name=config.companion_name,
        personality_note=config.personality_note,
        is_stack=req.is_stack,
    )
    try:
        reply = await llm.chat(messages, options={"temperature": 0.92, "num_predict": 58})
        reply = reply.strip().strip('"')
        emotion = "curious" if "?" in reply else "happy"
        return {"reply": reply, "emotion": emotion, "generated": bool(reply)}
    except Exception:
        return {"reply": "", "emotion": "happy", "generated": False}


@app.post("/interact/react")
async def react_to_physical_interaction(req: PhysicalInteractRequest) -> Dict[str, Any]:
    """Cooldown-gated, personality-based AI reaction when the user playfully picks up/tosses Riko."""
    global _last_interact_react_ts
    mood_snap = mood_engine.on_physical_interaction(req.interaction, req.prev_activity, req.energy)
    now = time.monotonic()
    if now - _last_interact_react_ts < INTERACT_REACT_COOLDOWN_SEC:
        return {"reply": "", "emotion": mood_snap["mood"], "generated": False, "cooldown": True}

    connected, _models = await llm.check_health()
    if not connected or (model_setup and model_setup.state != "ready"):
        return {"reply": "", "emotion": "talk", "generated": False}

    _last_interact_react_ts = now
    messages = build_physical_reaction_prompt(
        interaction=req.interaction,
        prev_activity=req.prev_activity,
        energy=req.energy,
        was_dizzy=req.was_dizzy,
        companion_name=config.companion_name,
        personality_note=config.personality_note,
    )
    try:
        reply = await llm.chat(messages, options={"temperature": 0.95, "num_predict": 42})
        reply = reply.strip().strip('"')
        emotion = "curious" if "?" in reply else ("happy" if req.interaction == "gentle_drop" else "talk")
        return {"reply": reply, "emotion": emotion, "generated": bool(reply)}
    except Exception:
        return {"reply": "", "emotion": "talk", "generated": False}


@app.post("/books/read_tick")
async def read_tick() -> Dict[str, Any]:
    """Called quietly while Riko sits & reads in his room so he progresses through a book naturally."""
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
        result = await kb.ingest_file_with_visuals(
            file_path=Path(req.file_path),
            ollama_url=llm.base_url,
            active_model=llm.model_name,
            configured_vision_model=config.vision_model,
            title=req.title or None,
            visibility=vis,
            copy_to_books_dir=True,
        )
        book_watcher.queue_delivery(result)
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
    history_limit = config.max_history_turns * 2
    recent = store.get_recent_messages(
        limit=history_limit,
        recording_safe=req.recording_safe,
    )
    memories = store.get_relevant_memories(
        query_text=user_text,
        limit=8,
        recording_safe=req.recording_safe,
    )
    past_chats = store.search_past_conversations(
        query_text=user_text,
        skip_recent_count=history_limit,
        limit=4,
        recording_safe=req.recording_safe,
    )
    needs_state = store.get_state("needs", {})
    cur_energy = float(needs_state.get("energy", 0.7)) if isinstance(needs_state, dict) else 0.7
    active_mood, mood_ctx = mood_engine.on_user_message(user_text, energy=cur_energy)

    bookshelf_summary = kb.get_shelf_summary(recording_safe=req.recording_safe)
    book_passages = kb.search(
        query=user_text,
        limit=4,
        recording_safe=req.recording_safe,
    )
    caps = await detect_vision_capabilities(llm.base_url, llm.model_name, config.vision_model)
    vision_note = caps.get("status_note", "") if any(
        d.get("doc_type") in ("manga", "illustrated") for d in kb.list_documents(recording_safe=req.recording_safe)
    ) else ""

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
            vision_note=vision_note,
            mood_context=mood_ctx,
            past_chat_snippets=past_chats,
        ),
    }
    messages = [system_msg] + recent + [{"role": "user", "content": user_text}]

    try:
        # Single local inference call on the critical path (no blocking 2nd round-trip!)
        reply = await llm.chat(messages)
        active_model = await llm.resolve_model()

        # Map realistic mood + natural conversational cues to varied animations (never spamming jump!)
        low_reply = reply.lower()
        low_user = user_text.lower()
        if active_mood in ("sad", "grumpy", "sleepy"):
            emotion = active_mood
        elif any(w in low_reply for w in ("haha", "hehe", "lol", "lmao", "funny", "kidding", "joking")):
            emotion = "chuckle"
        elif any(w in low_user for w in ("hi", "hey", "hello", "yo", "sup", "good morning", "bye")) and len(user_text) < 28:
            emotion = "wave"
        elif any(w in low_reply for w in ("don't know", "no idea", "not sure", "beats me", "forgot", "oops", "my bad")):
            emotion = "shy"
        elif "?" in reply:
            emotion = "curious"
        elif "!" in reply and active_mood == "happy":
            emotion = "happy"
        elif "!" in reply:
            emotion = "nod"
        else:
            emotion = "talk"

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

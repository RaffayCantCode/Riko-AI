# Riko — My Little AI Companion (Master Design & Architecture)

## 1. Vision & Core Philosophy
Riko is a personal, expandable local-first AI companion living inside a cozy top-down 3/4 pixel-art sandbox room. He is **not** a productivity assistant or chatbot with a skin—he is a little digital companion with his own routines, emotions, persistent memories, and growing library of knowledge.

- **Alive when idle**: Riko wanders, reads books, sits at his desk, explores furniture, gets sleepy, and naps on his own using lightweight game systems (the LLM does not run continuously).
- **Responsive to you**: The moment you start typing, he pauses what he's doing, turns toward you, and listens. When you're done talking, he naturally returns to his activities.
- **Model-agnostic identity**: The local LLM (Ollama, e.g. Qwen 2.5 1.5B/3B) is strictly decoupled from Riko's game world, personality, SQLite memory, and RAG knowledge base so upgrading his brain never resets who he is.
- **Retro 8-bit voice**: Expressive letter-by-letter dialogue with Undertale / Stardew Valley-style synthesized electronic chirps whose pitch and tempo shift with his mood.

---

## 2. Visual Direction
- **Perspective**: Cozy top-down 3/4 view (warm wood floors, soft lamp lighting, rugs, plants, lived-in details).
- **Hybrid 2D + Pixelated 3D Character**:
  - **World & Furniture (`Godot 2D`)**: Crisp 2D pixel-art tilemap and sprites so decorating, placing furniture, and expanding rooms is fast and flexible.
  - **Riko (`3D Chibi -> Pixel SubViewport`)**: A cute, stylized chibi 3D character (built as a clean articulated rig in Godot 3D and swappable with a custom Blender `.glb` rig) rendered through a low-resolution `SubViewport` with an orthographic/3/4 matched camera, flat toon shading, nearest-neighbor filtering, a subtle warm-dark pixel outline shader, and a grounded 2D contact shadow.

---

## 3. System Architecture (Approach 1: Decoupled Client + Local Brain)

```
+---------------------------------------+         HTTP / WebSocket          +--------------------------------------+
|          Godot 4 (2D Client)          | <-------------------------------> |      Python Brain Service (Local)    |
|---------------------------------------|           localhost:8765          |--------------------------------------|
| - Cozy Room (2D pixel art & lighting) |                                   | - FastAPI + Uvicorn                  |
| - Riko 3D Chibi SubViewport & Anims   |                                   | - Swappable LLM Adapter (Ollama)     |
| - Movement, Pathfinding & Y-Sorting   |                                   | - Personality & Emotion Engine       |
| - Autonomous Utility Behavior Loop    |                                   | - SQLite (Memories, Habits, State)   |
| - Dialogue Box & 8-bit Chirp Synth    |                                   | - Local Vector Store (RAG Books/PDF) |
| - Drag-and-Drop File Intake           |                                   | - Background Document Ingestion      |
+---------------------------------------+                                   +--------------------------------------+
```

### Key Boundaries
1. **Godot owns real-time life**: Rendering, animations, physics/navigation, furniture interaction points, autonomous idle scheduling, audio chirps, and UI.
2. **Python owns mind & memory**: Prompt assembly, Ollama streaming, emotional state updates, short-term/long-term SQLite memory, and document chunking + RAG retrieval.
3. **Zero cloud lock-in**: Everything runs locally with SQLite + local embeddings + Ollama.

---

## 4. Phased Roadmap

1. **Phase 1 — Room, Chibi Character, Movement & Animations** *(Done)*
   - Cozy top-down 3/4 pixel-art bedroom (bed, desk, chair, bookshelf, rug, warm lamp, plants).
   - Blender 3D chibi Riko rendered cleanly into 2D pixel space with smooth movement and animations (`idle`, `walk`, `sit`, `read`, `sleep`, `talk`, `think`, `happy`, `curious`, `sleepy`).
   - Click-to-walk / WASD preview movement + furniture interaction spots.
2. **Phase 2 — Local LLM & Working Dialogue System** *(In Progress)*
   - Python FastAPI brain service + Ollama connector (Qwen 2.5 1.5B/3B) with 100% live, unscripted responses (zero canned quotes or hardcoded keyword rules).
   - Typing detection (Riko pauses & turns toward you as soon as you start typing), letter-by-letter dialogue box, and early 8-bit chirp voice.
   - Clean Recording Mode toggle (`F2`) with smooth cinematic follow-camera, zoom framing (`F3`), and minimal UI chrome.
3. **Phase 3 — Autonomous Behaviour & Environmental Interactions**
   - Utility-based AI (needs: energy, curiosity, comfort) driving autonomous reading, napping, sitting, exploring, and returning to activities after chats.
4. **Phase 4 — Persistent Personality, Memories, Emotional States & Privacy Layer**
   - SQLite persistence for Riko's traits, moods, episodic memories, and conversation summaries across restarts and episodes.
   - **Private / Recording-Safe Mode**: Every memory and conversation carries a `visibility` flag (`public` / `private`). When Recording Mode (or Privacy Lock) is active, the Python brain strictly excludes all `private` memories from context retrieval so personal chats never leak on camera.
5. **Phase 5 — Document Importing, Reading Animations & Expandable Knowledge**
   - Drag-and-drop PDFs/books/notes into his room -> Riko walks over, picks up a book, sits & plays his reading animation while Python chunks and indexes into a local vector DB for RAG Q&A.
   - Documents also support `private` vs. `public` visibility tags so personal notes stay excluded during recordings.
6. **Phase 6 — Building, Furniture Placement, Outfits & World Expansion**
   - Grid-based placement mode, placing furniture, decorating, expanding rooms, and swappable chibi outfits/accessories—persisting across sessions for organic continuity.
7. **Phase 7 — Polish, 8-bit Dialogue Voice & Content-Creator Tools**
   - Refined procedural 8-bit chirp voice, ambient lighting/particles, day-night cozy atmosphere, and optional community-episode helpers (e.g. a local book/question suggestion tray without ever scripting Riko's answers).

---

## 5. Content Creation & Privacy Architecture (Optional Layer)
Riko remains **first and foremost a personal companion**; content-creation features are optional and stay completely out of the way during everyday use.

- **Unscripted Continuity**: All conversations, book discoveries, autonomous routines, room upgrades, and outfit changes are genuine and persisted locally, naturally creating episode-to-episode continuity for YouTube videos or Shorts.
- **Clean Recording Mode (`F2`)**: Hides non-essential status UI, enables a smooth cinematic `Camera2D` that softly tracks Riko with switchable framing (`F3`: Full Room, Cozy Close-up, or Shorts-friendly tight follow), while keeping dialogue crisp and readable and 8-bit voice chirps clean.
- **Hard Privacy Boundary (Database-Enforced)**: When Private / Recording-Safe Mode is toggled on, the Python brain enforces privacy at the storage query level (filtering SQLite memories, conversation history, and RAG document chunks) rather than relying on LLM prompt instructions alone—guaranteeing sensitive personal data cannot surface during recordings.


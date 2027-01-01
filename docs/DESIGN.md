# Riko AI — Master Design, Architecture & Future Planning

## 1. Vision & Dual Identity
On the surface, **Riko** is a cozy, lightweight local AI roommate living inside his own top-down pixel-art home—someone chill you can talk to about anything, hand books and manga to, watch live out his day, and even playfully pick up and toss around his room.

**Underneath the surface**, Riko AI is a **local-first AI model trainer & personal knowledge workbench**:
- **Swappable Brain, Persistent Identity**: The local LLM (Ollama / GGUF) is strictly decoupled from Riko's game world, SQLite episodic memory, and multi-format RAG library. You can run the default lightweight model on an ordinary or low-end PC today—or drop a powerhouse local model into Riko's brain tomorrow without losing a single memory, book, or day of history.
- **Gradual Learning Buddy**: Every conversation can organically teach Riko lasting `FRIEND:` and `LEARNED:` facts, while every PDF, DOCX, DOC, MD, TXT, or manga folder you place in `Documents\Riko AI\books\` grows his searchable local knowledge base.
- **Future Mode Toggle — Companion vs. Pro Assistant**: By default, Riko stays his relaxed, slightly goofy roommate self (**Companion Mode**). In a planned future Settings update, users who plug in a stronger local model will be able to toggle **Pro / Smart Assistant Mode**, turning Riko's same local brain, private documents, and knowledge base into a sharp, high-capability personal assistant whenever they want—and flipping right back to chill roommate mode anytime.

---

## 2. Visual Direction & Low-End PC Optimization
- **Perspective**: Cozy top-down 3/4 pixel-art bedroom + gradually evolving launcher (Moving-In Cottage → Top-Down World Overview with curling chimney smoke → Live Peek Inside His House).
- **Hybrid 2D + Pixelated 3D Character**:
  - **World & Furniture (`Godot 4 GL Compatibility`)**: Crisp 2D pixel-art sprites, dynamic expanding wooden bookshelves (1 shelf → 2 shelves → 4-tier grand library), and real-time Day/Night lighting.
  - **Riko (`3D Chibi -> Low-Res Pixel SubViewport`)**: Blender chibi rig rendered with flat toon shading, nearest-neighbor filtering, 1px warm-espresso outline + crisp golden hover rim when grabbable.
- **Built for Low-End PCs**:
  - Uses Godot `GL Compatibility` at 30 FPS focused / 8 FPS backgrounded, throttled particle & bookshelf redraws, cached OCR/vision capability checks, streaming low-RAM document extraction, and 8-bit KV cache (`OLLAMA_KV_CACHE_TYPE=q8_0`) + Flash Attention with automatic Vulkan GPU acceleration and CPU fallback.

---

## 3. System Architecture & Packaged Layout

### Clean End-User ZIP Layout
```text
Riko-AI/
├── Riko.exe                 # Double-click this — everything else stays neatly tucked away
└── brain/
    ├── brain_server.exe     # Local FastAPI + SQLite + RAG + Live Book Watcher + Downloader
    ├── Notice.txt           # Model license notice
    └── ollama/              # Slim local Ollama runtime (CPU + Vulkan GPU) & model seed
```

### Decoupled Runtime Modules
```
+---------------------------------------+            HTTP (local)           +-----------------------------------------+
|        Godot 4 Client (Riko.exe)      | <-------------------------------> |    Python Brain (brain_server.exe)      |
|---------------------------------------|         127.0.0.1:8765            |-----------------------------------------|
| - Evolving Pixel-Art Main Menu        |                                   | - FastAPI + Uvicorn (low-overhead)      |
| - Resumable Download & Setup UI       |                                   | - Parallel Range Downloader & Verifier  |
| - Cozy Room, Day/Night & Dynamic Shelf|                                   | - Swappable LLM Adapter (Ollama/GGUF)   |
| - 3D Chibi, A* Autonomy & Deliveries  |                                   | - Multi-Format Extractor (PDF/DOCX/CBZ) |
| - Playful Grab/Carry/Throw Physics    |                                   | - Local OCR + Optional Vision Pipeline  |
| - 8-Bit Chirp & World SFX Synth       |                                   | - Live Books Folder Watcher             |
+---------------------------------------+                                   | - Private SQLite Memory & FTS5 RAG      |
                                                                            +-----------------------------------------+
```

---

## 4. Development Progress & Future Planning

### Completed Foundation
- **Cozy Living Room & Autonomous Life**: Blender 3D chibi blended into 2D pixel art, A* pathfinding, bed/chair/desk/bookshelf routines, hidden quirks with gradual progression, independent Day/Night cycle, and real-time Day counter.
- **Evolving Main Menu & Robust Local Model Manager**: Animated 3-stage evolving launcher, parallel resumable HTTP Range downloader with verified GitHub + Ollama Registry failover, speed/connection/retry settings, safe cancel with resume, checksum verification, and manual `.gguf` import.
- **Living Bookshelf, Multi-Format & Manga Reading**: Supports `.pdf`, `.docx`, `.doc`, `.md`, `.txt`, `.cbz`, and manga image folders; live background folder watcher; doorbell package delivery & AI unboxing reactions; dynamically expanding bookshelves with cover-thumbnail hover cards; local OCR + optional local Vision AI pipeline with honest capability reporting.
- **Playful Physics Sandbox**: Hover outline indicator, click-and-hold pickup, gentle drops, comical capped throws with motion trails, soft wall bounces, dizzy recovery, 8-bit SFX, and cooldown-gated personality reactions.
- **Strict Local Privacy & Recording Tools**: All saves live in `Documents\Riko AI\`; `F2` Clean Recording Mode, `F3` zoom framing, `F4` DB-enforced Safe Mode, `F5` time preview.

### Planned Future Roadmap
1. **Companion Mode vs. Pro Assistant Mode (Settings Toggle)**
   - Default **Companion Mode**: chill, cozy roommate energy.
   - Optional **Pro Assistant Mode**: unlockable in Settings for users running stronger local models who want Riko to act as a sharp, focused local AI assistant over their private books, notes, and projects—with zero cloud dependency.
2. **Model Trainer & Fine-Tuning Workbench**
   - Built-in lightweight profile export/import, curated knowledge collections, and guided local model/LoRA swap workflows so Riko doubles as a friendly front-end for personal local AI training.
3. **In-App Character & Room Customization**
   - Swappable chibi outfits/colors, grid-based furniture placement, room decorating, and expandable house rooms.
4. **Cozy Ambient Soundscapes**
   - Optional rain-on-window, fireplace crackle, and soft lo-fi ambience on dedicated audio mixer channels.

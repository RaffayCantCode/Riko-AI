<div align="center">

<img src="docs/media/riko-logo.png" alt="Riko AI Pixel Logo" width="112" />

# ✦ Riko AI ✦

**Built with Llama** · Llama 3.2 3B · 4-bit · Automatic GPU (Vulkan) / CPU · 100% Local

<p>
  <a href="https://github.com/RaffayCantCode/Riko-AI/releases/latest">
    <img src="https://img.shields.io/badge/Download-Latest%20Windows%20ZIP-d97354?style=for-the-badge&logo=windows&logoColor=white" alt="Download Latest Windows ZIP" />
  </a>
  <img src="https://img.shields.io/badge/Godot-4.8-478cbf?style=for-the-badge&logo=godotengine&logoColor=white" alt="Godot 4.8" />
  <img src="https://img.shields.io/badge/Local%20AI-Ollama%20%2F%20GGUF-2b1e1c?style=for-the-badge" alt="Local Ollama & GGUF" />
  <img src="https://img.shields.io/badge/Privacy-100%25%20Local-6f9974?style=for-the-badge" alt="100% Local" />
  <a href="LICENSE">
    <img src="https://img.shields.io/badge/License-MIT-e3ad4b?style=for-the-badge" alt="MIT License" />
  </a>
</p>

### *Hey — feeling a little lonely?*
**Meet Riko: a tiny, open-source, local AI companion living in his own cozy pixel-art home — and a private local AI trainer underneath.**

### **[⬇ Download Latest Riko AI for Windows (ZIP)](https://github.com/RaffayCantCode/Riko-AI/releases/latest)**

> **Zero-setup first run:** Extract the ZIP and double-click **`Riko.exe`** — everything else is tucked neatly inside `brain/`. On first launch, Riko's resumable downloader fetches his local brain once (with parallel streams, pause/resume, and manual `.gguf` support). After that, everything runs **100% offline**.

<br />

<img src="docs/media/riko-chat-demo.gif" alt="Tossing a note into Riko's cozy room and getting a live reply" width="760" />

<br />

*On the surface: a chill little digital roommate who lives his own life, reads your books, and hangs out in his room.*<br />
*Underneath the surface: a lightweight, private local AI workbench where you can feed documents, build persistent memory, and drop in any local model you want.*

</div>

---

## Why Riko?

Most AI apps wait silently in a blank white box until you ask them to write an email. **Riko is different.**

He lives inside a cozy top-down pixel-art room (a stylized 3D Blender chibi blended right into 2D pixel art). When you aren't chatting, he minds his own business—wandering around, gazing out his window, checking his plants, scrolling through his bookshelf, curling up in his armchair to read, doodling at his desk, stretching, humming, daydreaming, or climbing into bed when he gets sleepy.

- **Toss-a-Note Dialogue**: Start typing anywhere and press **`Enter`** — your message arcs across the room as a sparkling parchment note. Riko catches it with an 8-bit chime and replies naturally in crisp, paginated RPG speech bubbles with retro Undertale/Stardew-style voice chirps.
- **Playful Physics Sandbox**: Hover over Riko for a soft golden outline, then **click and hold** to pick him up, carry him around, gently drop him, or playfully toss him across his room (complete with panicked kicks, cartoon spin trails, soft wall bounces, dizzy recovery, and personality-driven reactions!).
- **Built for Low-End PCs**: Runs on Godot `GL Compatibility` at 30 FPS (8 FPS when unfocused), uses 8-bit KV caching + Vulkan GPU acceleration with automatic CPU fallback, and streams books in the background with minimal RAM and CPU.

<div align="center">
  <img src="docs/media/riko-menu-demo.gif" alt="Riko AI cozy pixel-art launcher" width="760" />
</div>

---

## A Living Bookshelf (Books, Docs, Illustrated PDFs & Manga!)

Click Riko's **bookshelf** to open your Books folder directly (or drag-and-drop any **`.pdf`**, **`.docx`**, **`.doc`**, **`.md`**, **`.txt`**, **`.cbz`**, or **manga folder** straight onto his window):

1. **Ding-Dong! Special Delivery**: When you add a book and return to Riko's room, his doorbell rings once — he walks to the door to pick up a single parcel (or carries a whole **stack of books** straight to his shelf if you dropped multiple files at once!). Prefer instant shelving? Flip on **Settings → General → Quiet book imports**.
2. **Dynamically Expanding Bookshelf**: Every book appears as a crisp spine inside his wooden bookshelf—never overflowing! Once your library passes **18 books**, Riko unlocks a **second matching bookshelf**, and at **37+ books** both upgrade into a **4-tier grand library**.
3. **Hover Any Book**: Move your mouse over any book spine to inspect a cozy parchment card showing its **real cover thumbnail**, title, format (`PDF`, `DOCX`, `MANGA`, `MD`, `TXT`), and reading progress.
4. **Gradual Reading & Honest Visual AI**: Riko reads at his own pace (no spoilers ahead of where he's read!). For illustrated books and manga, Riko supports local OCR plus optional local Ollama vision models (`qwen2.5vl:3b`, `moondream`, `llama3.2-vision`) and honestly tells you which visual capabilities are active.

---

## A Living Room That Passes Time

<div align="center">
  <img src="docs/media/riko-world-demo.gif" alt="Riko's room flowing from Morning through Daytime sunbeams, Golden Evening, and Cozy Starry Night" width="760" />
</div>

- **Independent Day / Night Cycle**: Morning sunbeams, bright daytime clouds, golden evening glow, and cozy starry nights (`F5` to preview phases).
- **Real-Time Day Counter (`Day 1`, `Day 2`, `Day 14`...)**: Tracks real calendar days since you first met Riko—even while the app is closed.

---

## Clean Folder Layout & Strict Local Privacy

### Extracted App Folder
```text
Riko-AI/
├── Riko.exe                 # Double-click to play — that's all you ever need!
└── brain/                   # Local AI engine & Ollama runtime neatly tucked away
```

### Your Personal Saves (100% Private, Never Inside the App Folder)
```text
Documents\Riko AI\
├── config.json              # Rename Riko, swap Ollama/vision models, add personality notes
├── download_prefs.json      # Saved download provider, speed limit & resume preferences
├── data\
│   ├── memory.db            # Private conversations, learned memories, Day counter & room state
│   ├── knowledge.db         # Local SQLite FTS5 RAG index of your books & manga pages
│   └── book_cache\          # Cached cover thumbnails & per-page OCR/visual analysis
└── books\                   # Drop .pdf, .docx, .doc, .md, .txt, .cbz or manga folders here!
```

- **No cloud accounts. No API bills. No tracking.**
- **Swap Any Local Model**: Use **Settings → General → Local model** or **Downloads → Select .gguf Model** to plug any compatible local model into Riko's brain while keeping all memories and books intact.

---

## Controls

| Action | Control |
| :--- | :--- |
| Toss a note into Riko's room | Start typing anywhere + **`Enter`** |
| Pick up, carry, or playfully toss Riko | Hover over Riko + **Click & hold / flick** |
| Open Riko's Books folder | **Click his bookshelf** → **`Open Library Folder`** (or drag files onto the window) |
| Inspect a book's cover & reading progress | **Hover over any book spine** on his bookshelf |
| Pause / Settings / Return to Main Menu | **`Esc`** or top-right **`❚❚`** button |
| Clean Recording Mode (cinematic follow + Safe Mode) | **`F2`** |
| Cycle camera zoom (`3×` Full / `4×` Close-up / `5×` Shorts) | **`F3`** |
| Toggle Private / Recording-Safe Mode | **`F4`** |
| Preview next time-of-day phase | **`F5`** |

---

## Run or Build from Source

```powershell
git clone https://github.com/RaffayCantCode/Riko-AI.git
cd Riko-AI
py -3 -m venv .venv
.\.venv\Scripts\pip install -r brain\requirements.txt

# Run tests
.\.venv\Scripts\python -m unittest tools/test_model_setup.py tools/test_launcher.py tools/test_books_and_vision.py -v

# Build standalone Windows ZIP (Riko.exe + brain/ folder; requires Godot 4.8)
.\tools\build_release.ps1
```

---

## Future Roadmap

Here's what's planned next for Riko AI:

- [ ] **Companion Mode ↔ Pro Assistant Mode (Settings Toggle)** — Keep Riko as a chill, goofy roommate by default, or flip a switch in Settings (especially when running a stronger local model) to turn his same local brain and knowledge library into a sharp, professional private assistant.
- [ ] **Local AI Model Trainer & Knowledge Profiles** — Exportable/importable knowledge packs, curated book collections, and guided custom local model / LoRA tuning right from the launcher.
- [ ] **In-App Character & Room Customization** — Swappable chibi outfits/colors, grid-based furniture placement, room decorating, and expandable house rooms.
- [ ] **Ambient Cozy Soundscapes** — Optional rain on the window, fireplace crackle, and soft ambient audio channels.


---

<div align="center">
  <sub>Built with love using Godot 4, Blender, Python, FastAPI, SQLite & Ollama · Released under the <a href="LICENSE">MIT License</a></sub>
</div>

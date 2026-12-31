<div align="center">

# ✦ Riko AI ✦

### *Hey — feeling a little lonely?*
**Meet Riko: a tiny, open-source, 100% local AI companion living in his own cozy pixel-art room.**

<p>
  <a href="https://github.com/RaffayCantCode/Riko-AI/releases/latest">
    <img src="https://img.shields.io/badge/Download-v1.0.0%20Windows-d97354?style=for-the-badge&logo=windows&logoColor=white" alt="Download v1.0.0" />
  </a>
  <img src="https://img.shields.io/badge/Godot-4.8-478cbf?style=for-the-badge&logo=godotengine&logoColor=white" alt="Godot 4.8" />
  <img src="https://img.shields.io/badge/Local%20AI-Ollama-2b1e1c?style=for-the-badge" alt="Local Ollama" />
  <img src="https://img.shields.io/badge/Privacy-100%25%20Local-6f9974?style=for-the-badge" alt="100% Local" />
  <a href="LICENSE">
    <img src="https://img.shields.io/badge/License-MIT-e3ad4b?style=for-the-badge" alt="MIT License" />
  </a>
</p>

<br />

<img src="docs/media/riko-chat-demo.gif" alt="Tossing a note into Riko's cozy room and getting a live reply" width="760" />

<br />

*Not another productivity bot. Not ChatGPT with a skin.*<br />
*Just a chill little digital buddy who lives his own life, remembers you, reads the books you give him, and hangs out in his room.*

</div>

---

## Why Riko?

Most AI apps wait silently in a blank white box until you ask them to write an email. **Riko is different.**

He lives inside a cozy top-down pixel-art bedroom (rendered with a stylized 3D Blender chibi blended right into 2D pixel art). When you aren't talking to him, he minds his own business—wandering around, gazing out his window, checking his plants, browsing his bookshelf, curling up in his armchair to read, or climbing into bed when he gets sleepy.

When you want to hang out, just start typing and press **Enter**. Your message physically arcs across the room as a sparkling parchment note straight to Riko. He catches it with a retro 8-bit chime, turns toward you, and chats back naturally in an in-world comic speech bubble—with Undertale/Stardew-style 8-bit chirps—before turning back around to live his day.

---

## A Living Room That Actually Passes Time

<div align="center">
  <img src="docs/media/riko-world-demo.gif" alt="Riko's room flowing from Morning through Daytime sunbeams, Golden Evening, and Cozy Starry Night" width="760" />
</div>

- **Independent Day / Night Cycle**: Watch his room flow naturally from bright **Morning** and **Daytime** (drifting pixel clouds & warm floor sunbeams) into **Golden Evening** and **Cozy Starry Night** (crescent moon, twinkling stars, and warm glowing floor lamps).
- **Real-Time Day Counter (`Day 1`, `Day 2`, `Day 14`...)**: The top-right badge tracks real calendar days since the day you first met your companion—advancing automatically every day even when the app is closed.
- **100% Autonomous**: Powered by a utility-based needs system (`energy`, `curiosity`, `comfort`, `restlessness`) and A* grid pathfinding around furniture—no fixed scripted loops, and no puppeteering controls.

---

## A Living Bookshelf (He Actually Reads Your Books)

Don't just dump a PDF into a chatbot and watch it magically recite page 412 instantly.

Drop any **`.pdf`**, **`.txt`**, or **`.md`** file into your personal `Documents\Riko AI\books\` folder (or drag-and-drop it straight onto Riko's window):

1. **It appears on his wooden bookshelf** as a new pixel book spine with a gentle **golden twinkle** (`unread`).
2. **He doesn't know what's inside yet.** Ask *"Hey, have you read that book yet?"* and he'll honestly tell you he hasn't cracked it open yet.
3. **He reads it on his own time.** When he gets curious, he walks over, opens his book in his armchair, and genuinely reads through it passage by passage (a tiny **coral bookmark ribbon** appears on the spine while he's partway through!).
4. **No spoilers ahead of where he is.** His local RAG knowledge base only unlocks passages he has actually read so far—so at 40% he only knows the first 40%, and once he finishes, he remembers the whole book forever.

*(Click his wooden bookshelf anytime to peek at his titles and reading progress!)*

---

## 100% Private, Local & Yours

Just like a real PC game, **zero personal data is ever stored inside the app folder**. Everything private lives strictly on your own computer inside your `Documents` folder:

```text
Documents\Riko AI\
├── config.json          # Rename your companion, switch Ollama models, add personality notes
├── data\
│   ├── memory.db        # Private conversations, long-term memories, Day counter & room state
│   └── knowledge.db     # Local SQLite FTS5 RAG index of your books
└── books\               # Drop your .pdf, .txt, and .md books here!
```

- **No cloud accounts. No API bills. No tracking.** Runs locally on your GPU/CPU via Ollama (`llama3.2:3b` by default).
- **Creator & Recording-Safe Privacy Mode (`F2` / `F4`)**: Recording a YouTube Short or streaming? Hit **`F2`** for Clean Recording Mode (smooth cinematic follow-camera, crisp readable bubbles, Day badge kept clean, debug UI hidden) and hard **database-level privacy filtering**—any `private` conversations or `private_` books are strictly excluded from SQLite queries so nothing personal can ever surface on camera.

---

## Make Him Yours (Open-Source & Customizable)

Riko doesn't have to be named Riko, and he doesn't have to stay locked to one model. Open `Documents\Riko AI\config.json`:

```json
{
  "companion_name": "Riko",
  "model": "llama3.2:3b",
  "ollama_url": "http://127.0.0.1:11434",
  "personality_note": "",
  "max_history_turns": 12
}
```

- **Rename him** to anything you want—window title, UI, and identity update automatically.
- **Upgrade his brain anytime** (`llama3.2:3b`, `gemma3:4b`, `qwen2.5:7b`, etc.) without losing a single memory, Day count, or book on his shelf.
- **Mod the art & 3D chibi**: Both the procedural pixel-art generator ([tools/generate_pixel_assets.py](tools/generate_pixel_assets.py)) and the full Blender source ([assets/blender/riko_chibi.blend](assets/blender/riko_chibi.blend)) are right in the repo.

---

## Seamless Background Auto-Updates

When you run the standalone `Riko.exe`, it quietly checks GitHub Releases in the background on startup:
- If a new update is out, it downloads and stages it silently without interrupting Riko or your conversation.
- Once ready, a subtle pill appears in the corner: **`✦ v1.x.x ready — Restart to update`**.
- Click **Restart** whenever you're ready—it updates `Riko.exe` and `brain_server.exe` cleanly in place (never touching your `Documents\Riko AI\` memories or books!) and relaunches right back into his room.

---

## Quick Start

### Option 1: Download Standalone Windows App *(Recommended)*
1. Download the latest **`Riko-AI-v1.0.0-win64.zip`** from [**Releases**](https://github.com/RaffayCantCode/Riko-AI/releases/latest) and extract it anywhere.
2. Make sure [Ollama](https://ollama.com) is installed with `ollama pull llama3.2:3b` *(or use the bundled all-in-one release if provided)*.
3. Double-click **`Riko.exe`** — that's it! (The local brain starts invisibly and shuts down cleanly when you close the window.)

### Option 2: Run / Build from Source
```powershell
# 1. Clone and install Python dependencies
git clone https://github.com/RaffayCantCode/Riko-AI.git
cd Riko-AI
py -3 -m venv .venv
.\.venv\Scripts\pip install -r brain\requirements.txt

# 2. Pull the default lightweight local model
ollama pull llama3.2:3b

# 3. Compile standalone Riko.exe + brain_server.exe (requires Godot 4.8)
.\tools\build_release.ps1
```

---

## Controls

| Action | Control |
| :--- | :--- |
| Toss a note into Riko's room | Start typing anywhere (or click bottom pill) + **`Enter`** |
| Add a book to his bookshelf | Drop `.pdf` / `.txt` / `.md` into `Documents\Riko AI\books\` or drag onto window |
| Peek at bookshelf & reading progress | **Click the wooden bookshelf** |
| Clean Recording Mode (cinematic follow + Safe Mode) | **`F2`** |
| Cycle camera zoom (`3×` Full / `4×` Close-up / `5×` Shorts) | **`F3`** |
| Toggle Private / Recording-Safe Mode | **`F4`** |
| Preview next time-of-day phase | **`F5`** |

---

## Roadmap
- [x] **v1.0.0** — Cozy 2D pixel room + Blender 3D chibi, A* autonomous routines, toss-a-note & in-world comic speech bubbles, 8-bit voice chirps, Living Bookshelf gradual RAG, real-time Day counter & Day/Night cycle, `Documents\Riko AI\` privacy isolation, standalone `Riko.exe`, and silent background Auto-Updater.
- [ ] **v1.1+** — In-app character customization & swappable chibi outfits/colors.
- [ ] **v1.2+** — Grid-based furniture placement, room decorating, and house expansion.
- [ ] **v1.3+** — Ambient soundscapes (rain on window, cozy fireplace crackle) & richer expressive reactions.

---

<div align="center">
  <sub>Built with love using Godot 4, Blender, Python, FastAPI, SQLite & Ollama · Released under the <a href="LICENSE">MIT License</a></sub>
</div>

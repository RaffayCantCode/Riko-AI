<div align="center">

<img src="docs/media/riko-logo.png" alt="Riko AI Pixel Logo" width="112" />

# ✦ Riko AI ✦

**Built with Llama** · Llama 3.2 1B Instruct · 4-bit · Local CPU/GPU inference

<p>
  <a href="https://github.com/RaffayCantCode/Riko-AI/releases/latest">
    <img src="https://img.shields.io/badge/Download-v1.0.0%20Windows-d97354?style=for-the-badge&logo=windows&logoColor=white" alt="Download v1.0.0" />
  </a>
  <img src="https://img.shields.io/badge/Godot-4.8-478cbf?style=for-the-badge&logo=godotengine&logoColor=white" alt="Godot 4.8" />
  <img src="https://img.shields.io/badge/Local%20AI-Ollama-2b1e1c?style=for-the-badge" alt="Local Ollama" />
  <img src="https://img.shields.io/badge/Privacy-Local%20Chat-6f9974?style=for-the-badge" alt="100% Local" />
  <a href="LICENSE">
    <img src="https://img.shields.io/badge/License-MIT-e3ad4b?style=for-the-badge" alt="MIT License" />
  </a>
</p>

### *Hey — feeling a little lonely?*
**Meet Riko: a tiny, open-source, local AI companion living in his own cozy pixel-art room.**

**[Download Riko for Windows x64](https://github.com/RaffayCantCode/Riko-AI/releases/latest/download/Riko-AI-v1.0.0-win64.zip)**

**Windows first start**

1. Download **Riko-AI-v1.0.0-win64.zip**. Right-click it and choose **Extract All**.
2. Double-click **Riko.exe** in the extracted folder. Keep the `ollama` folder beside it.
3. Leave the window open for the one-time **808 MB** model download from GitHub. Riko shows progress in the chat bar. If the connection drops, click **Retry**. Then type a message and press **Enter**.

No separate model selection, Ollama installation, Python or account needed. The initial transfer totals about **907 MB**. Future launches reuse the model and chat works offline. For everyday use, download just the Windows ZIP. GitHub's GGUF file is fetched automatically.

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

## Where Riko keeps your data

Just like a real PC game, **zero personal data is ever stored inside the app folder**. Everything private lives strictly on your own computer inside your `Documents` folder:

```text
Documents\Riko AI\
├── config.json          # Rename your companion, switch Ollama models, add personality notes
├── data\
│   ├── memory.db        # Private conversations, long-term memories, Day counter & room state
│   └── knowledge.db     # Local SQLite FTS5 RAG index of your books
└── books\               # Drop your .pdf, .txt, and .md books here!
```

- **No cloud accounts. No API bills. No tracking.** Runs locally on your CPU via bundled Ollama (Llama 3.2 1B, 4-bit).
- **Recording controls**: F2 hides the interface and F4 filters private records. Check what is already on screen before recording.

---

## How much memory does it use?

On a Windows x64 test PC the room and local services used about **420 MB idle** and **1.37 GB during chat**. Allow extra space for other apps. Riko loads the model on the first message and releases it after about 30 seconds of inactivity. Chat runs on the CPU. The room still uses a little graphics memory.

The default 1B model can mix up details, misread tone, or make up memories. Give it a correction if a reply feels off. You can use a stronger model with the same profile.

---

## Switch models (optional)

After first setup, the default works offline. To try a model from your own Ollama library, keep your memories, books and settings where they are.

1. Close Riko. Install [Ollama for Windows](https://ollama.com/download/windows) if needed, open it, and run `ollama list` in PowerShell. If you want a new model, run a command such as `ollama pull qwen3:1.7b` first.
2. Open `Documents\Riko AI\config.json` in Notepad. Change just the `model` line to the exact name from the list with `local:` in front. For example, use `"model": "local:qwen3:1.7b",`. Leave `ollama_url` at `http://127.0.0.1:11434`.
3. Save, reopen Riko, then check the active model at [local health](http://127.0.0.1:8765/health). If the model is missing, check the spelling and that your own Ollama is running.

**Switch back** by restoring `"model": "bundled",` and restarting. The personal model can stay installed. Larger models usually need more RAM.

For a custom GGUF, a different server port or a previous installation, see [model switching and packaging](docs/PACKAGING.md). You can also change the name and personality note in the same config file.

---

## Seamless Background Auto-Updates

When you run the standalone `Riko.exe`, it quietly checks GitHub Releases in the background on startup:
- If a new update is out, it downloads and stages it silently without interrupting Riko or your conversation.
- Once ready, a subtle pill appears in the corner: **`✦ v1.x.x ready — Restart to update`**.
- Click **Restart** whenever you're ready—it updates `Riko.exe` and `brain_server.exe` cleanly in place (never touching your `Documents\Riko AI\` memories or books!) and relaunches right back into his room.

---

## Installation and building

### Option 1: Download Standalone Windows App *(Recommended)*
1. Download the latest **`Riko-AI-v1.2.0-win64.zip`** from [**Releases**](https://github.com/RaffayCantCode/Riko-AI/releases/latest) and extract it anywhere.
2. Keep the ollama folder alongside the EXEs. Connect to the internet for the one-time 808 MB model download on launch. [First-run help and model switching](docs/PACKAGING.md).
3. Double-click **`Riko.exe`** — that's it! (The local brain starts invisibly and shuts down cleanly when you close the window.)

### Option 2: Run / Build from Source
```powershell
# 1. Clone and install Python dependencies
git clone https://github.com/RaffayCantCode/Riko-AI.git
cd Riko-AI
py -3 -m venv .venv
.\.venv\Scripts\pip install -r brain\requirements.txt

# 2. Pull the default lightweight local model
ollama pull llama3.2:1b-instruct-q4_K_M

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
- [x] **v1.2.0** — Small Windows ZIP, automatic model setup on first launch, offline chat and optional model switching.
- [x] **v1.0.0** — Cozy 2D pixel room + Blender 3D chibi, A* autonomous routines, toss-a-note & in-world comic speech bubbles, 8-bit voice chirps, Living Bookshelf gradual RAG, real-time Day counter & Day/Night cycle, `Documents\Riko AI\` privacy isolation, standalone `Riko.exe`, and silent background Auto-Updater.
- [ ] **Future** — In-app character customization & swappable chibi outfits/colors.
- [ ] **Future** — Grid-based furniture placement, room decorating, and house expansion.
- [ ] **Future** — Ambient soundscapes (rain on window, cozy fireplace crackle) & richer expressive reactions.

---

<div align="center">
  <sub>Built with love using Godot 4, Blender, Python, FastAPI, SQLite & Ollama · Released under the <a href="LICENSE">MIT License</a></sub>
</div>

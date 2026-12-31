# Packaging a Standalone Zero-Setup Release (`Riko.exe` + Pre-Loaded Model)

This guide shows how to package **Riko AI v1.0** into a single self-contained Windows folder/zip that friends can unzip and double-click **`Riko.exe`** with **zero Python setup, zero Godot install, and zero model downloads**.

> **Privacy Guarantee**: Even in a packaged `.exe`, every user's personal conversations, memories, Day counter, `config.json`, and books are stored privately in their own `%USERPROFILE%\Documents\Riko AI\` folder—never inside the app folder.

---

## Final Distributable Folder Layout

```text
Riko-AI-v1.0-win64/
├── Riko.exe              # Exported from Godot 4
├── brain_server.exe      # Bundled Python brain (built with PyInstaller)
└── ollama/
    ├── ollama.exe        # Portable Ollama binary + lib/ollama/
    ├── lib/
    └── models/           # Pre-pulled llama3.2:3b (copied from %USERPROFILE%\.ollama\models)
```

`BrainClient` in Godot (`game/scripts/brain_client.gd`) **already automatically detects** this layout:
- If `ollama/ollama.exe` and `ollama/models/` sit next to `Riko.exe`, it sets `OLLAMA_MODELS` to `./ollama/models` and runs Ollama silently in the background.
- If `brain_server.exe` sits next to `Riko.exe`, it launches it invisibly and shuts both down cleanly when the user closes `Riko.exe`.
- Advanced users can still swap to any other local model anytime by editing `Documents\Riko AI\config.json`!

---

## Step-by-Step Build Instructions

### 1. Build `brain_server.exe` (PyInstaller)
From the repo root:
```powershell
.\.venv\Scripts\pip install pyinstaller
.\.venv\Scripts\pyinstaller --onefile --noconsole --name brain_server `
  --hidden-import uvicorn.logging `
  --hidden-import uvicorn.loops.auto `
  --hidden-import uvicorn.protocols.http.auto `
  --hidden-import uvicorn.lifespan.on `
  brain\run_silent.py
```
Copy `dist\brain_server.exe` into your release folder `Riko-AI-v1.0-win64\`.

### 2. Export `Riko.exe` from Godot 4
1. Open `game/project.godot` in Godot 4.
2. Go to **Project → Export... → Add... → Windows Desktop**.
3. Enable **Embed PCK** (optional, keeps everything as one clean `Riko.exe`).
4. Click **Export Project** and save to `Riko-AI-v1.0-win64\Riko.exe`.

### 3. Bundle Ollama + Pre-Loaded `llama3.2:3b` Model
Copy your local Ollama runtime and pulled model into `Riko-AI-v1.0-win64\ollama\`:
- Copy `%LOCALAPPDATA%\Programs\Ollama\ollama.exe` and `%LOCALAPPDATA%\Programs\Ollama\lib\` → `Riko-AI-v1.0-win64\ollama\`
- Copy `%USERPROFILE%\.ollama\models\` (containing `llama3.2:3b`, ~2 GB) → `Riko-AI-v1.0-win64\ollama\models\`

### 4. Share It!
Zip `Riko-AI-v1.0-win64/` and upload it to **GitHub Releases** (never commit the 2 GB binaries into the Git source tree itself—keep the GitHub repo clean and lightweight for open-source contributors!).

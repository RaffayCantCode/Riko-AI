# Riko AI — Open-Source Local Pixel-Art AI Companion (v1.0)

An open-source, local-first cozy life-simulation AI companion built with **Godot 4 (2D + pixelated Blender 3D chibi)** and an embedded local **Python + Ollama (`llama3.2:3b`) + SQLite + Living Bookshelf RAG** brain—compiled into a **standalone Windows `.exe` application**.

Make him your own: rename him, tweak his personality, swap in any local Ollama model, customize the Blender model or room art, and drop your own PDFs onto his bookshelf—all while keeping your personal data **100% private** on your own PC.

---

## Features (v1.0)
- **One Standalone App (`Riko.exe`)**: Double-click `Riko.exe`—automatically launches its bundled `brain_server.exe` silently in the background and shuts it down cleanly when closed.
- **100% Autonomous Little World**: Paths around furniture (`AStarGrid2D`) to wander, browse his bookshelf, read in his armchair, sit at his desk, admire his plants/painting/window, and nap in bed on his own.
- **Interactive Toss-a-Note & In-World Speech Bubble**: Click the floating bottom pill (or just start typing anywhere) and press **Enter**—your message arcs into his room with golden sparkles, he catches it with an 8-bit chime, turns toward you, and replies inside a steady comic speech bubble with mood-tuned 8-bit voice chirps before going back to his day.
- **Living Bookshelf (Gradual Reading RAG)**: Drop any `.pdf`, `.txt`, or `.md` into `Documents\Riko AI\books\` (or drag-and-drop onto the window). It appears on his wooden bookshelf as **unread** with a golden twinkle—he gradually reads through it during his own reading sessions and honestly knows whether he hasn't started it yet, is partway through, or finished it!
- **Real-Time Day Counter & Day/Night Cycle**: Top-right badge (`☀ Day 1 · Daytime`) advances every real calendar day automatically, while his room flows smoothly through Morning, Daytime (clouds & floor sunbeams), Golden Evening, and Cozy Starry Night (warm glowing lamps).
- **Creator & Privacy Friendly**: Clean Recording Mode (`F2`), Cinematic Camera Zoom (`F3`), Time-of-Day Preview (`F5`), and database-enforced Private/Recording-Safe Mode (`F4`).

---

## Your Private Save Data (`Documents\Riko AI\`)
Like a PC game, **zero personal data is ever saved inside the project/app folder**:

```text
Documents\Riko AI\
├── config.json         # Customize companion name, local Ollama model, & personality note
├── data\
│   ├── memory.db       # Private conversations, long-term memories, Day counter & state
│   └── knowledge.db    # Local searchable index of your books
└── books\              # Drop your .pdf, .txt, or .md files here!
```

### Customizing Your Companion
Open `Documents\Riko AI\config.json`:
```json
{
  "companion_name": "Riko",
  "model": "llama3.2:3b",
  "ollama_url": "http://127.0.0.1:11434",
  "personality_note": "",
  "max_history_turns": 12
}
```
- Change `companion_name` to any name you like (the window title, prompts, and UI update automatically).
- Advanced users can switch `model` to any local Ollama model (`llama3.2:3b`, `gemma3:4b`, `qwen2.5:7b`, etc.) without losing memories or progress.

---

## Building / Recompiling the Standalone `.exe`
With Godot 4 and Python 3.10+ installed, run one command from PowerShell:
```powershell
.\tools\build_release.ps1
```
This compiles `dist\Riko-AI\brain_server.exe` and exports `dist\Riko-AI\Riko.exe`.

To also bundle Ollama + your pre-pulled `llama3.2:3b` model into `dist\Riko-AI\ollama\` for a zero-setup GitHub Release zip for friends:
```powershell
.\tools\build_release.ps1 -IncludeOllama
```
See [docs/PACKAGING.md](file:///c:/Users/Raffay/Documents/GitHub/Riko-AI/docs/PACKAGING.md) for details.

## Controls
- **Type anywhere / Click bottom pill + `Enter`**: Toss a note into his room.
- **Click the bookshelf**: Peek at books on his shelf & reading progress.
- **Drag & drop `.pdf`/`.txt`/`.md`**: Place a new unread book on his bookshelf (copies into `Documents\Riko AI\books\`).
- **`F2`**: Toggle Clean Recording Mode (hides debug status, keeps Day badge, smooth follow close-up + Safe Mode).
- **`F3`**: Cycle camera zoom (`3×` Full Room / `4×` Close-up / `5×` Shorts Follow).
- **`F4`**: Toggle Recording-Safe Privacy Mode (hides `private` memories & `private_` books at the SQLite layer).
- **`F5`**: Preview next time-of-day phase (Morning → Daytime → Evening → Night).

## License
MIT — see [LICENSE](file:///c:/Users/Raffay/Documents/GitHub/Riko-AI/LICENSE).

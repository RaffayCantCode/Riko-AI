# Riko AI 1.2.0 for Windows x64

Extract the entire ZIP and run **Riko.exe**. Keep both EXEs, Notice.txt and the ollama folder together. Built with Llama. The release includes Llama 3.2 1B (4-bit), the Ollama CLI, CPU libraries and license files. Chat works offline. The updater checks GitHub when connected.

## Share on GitHub

Attach **Riko-AI-v1.2.0-win64.zip** from dist to the v1.2.0 GitHub Release as a release asset. The dist folder is ignored by Git. Users need just this one download. The GitHub source archives and Riko.exe alone lack the runtime and weights. For a clean upgrade, extract into a new folder. The profile stays in Documents.

## Background resource use

Riko starts without loading the weights. The first chat loads the model into system RAM. All chat and memory calls request zero GPU layers. Ollama releases the model after 30 seconds without requests. The bundled runtime ships only CPU libraries. Switching to another local Ollama model keeps CPU inference.

The room uses Godot Compatibility at up to 30 FPS in focus and 10 FPS in the background. The window still uses graphics memory for the room, character and display buffers. Driver and display settings affect that amount.

### Windows measurements

In a fresh profile I sampled the sum of resident working sets of the visible app and its child processes every 120 ms. The six messages covered a breakfast joke, a Lord of the Rings debate and a personal conversation. The peak was 1,367 MB (decimal). Shared pages can count more than once. The room, backend and bundled service remained at 422 MB after the runner exited. Drivers, chat length and hardware affect these results.

| Process at peak | MB |
| --- | ---: |
| Llama inference | 938 |
| Godot room | 262 |
| Python service | 90 |
| Ollama | 60 |
| Console helpers | 16 |

The model stays at 2,048 context tokens with an 8-bit attention cache. The runner reported zero model VRAM. The model blob itself is about 808 MB. This release makes no guarantee of fitting under 1 GB during chat.

## Change models

1. Quit Riko. Keep personal models in a separate Ollama installation so they survive app upgrades. Open Ollama and run `ollama list` in PowerShell.
2. Open `Documents\Riko AI\config.json` with Notepad. Edit the existing model line, keeping the other fields and commas. For example, for an installed `llama3.2:3b` use `"model": "local:llama3.2:3b"`. The `local:` prefix is for Riko only. Keep `"ollama_url": "http://127.0.0.1:11434"` for standard Ollama.
3. Save, restart Riko and visit http://127.0.0.1:8765/health. Check `model` and `available_models`. To undo, set `"model": "bundled"`, restore the default URL, then restart.

The standalone app maps `bundled` to the included server at 127.0.0.1:11439. Old profiles saved `llama3.2:3b` by default, so that exact unprefixed tag on the original URL also selects the bundle. Other plain Ollama tags work as before. Source users run Ollama on port 11434. RIKO_MODEL and RIKO_OLLAMA_URL override JSON.

To import a GGUF, put a file named `Modelfile` next to it containing `FROM ./your-model.gguf` with its real file name. Open PowerShell there and run `ollama create roommate -f Modelfile`. Set `model` to `local:roommate:latest` and restart.

Memories, books and personality stay in your profile. Set RIKO_DATA_DIR to select a separate test profile.

## Build from the repo root

Install the project's Python dependencies in .venv, Godot 4.8 with Windows export templates and Windows Ollama under %LOCALAPPDATA%\Programs\Ollama with the CPU files under lib\ollama. The builder fetches the Ollama license and can download missing export templates.

```powershell
ollama pull llama3.2:1b-instruct-q4_K_M
.\tools\build_release.ps1
```

The script stages a fresh build, checks each referenced model blob against its manifest, and creates dist\Riko-AI-v1.2.0-win64.zip plus the runnable dist\Riko-AI folder. Only the selected manifest and its dependencies enter the ZIP. Share the ZIP from the builder since reused output folders may contain additional local files. The old -IncludeOllama flag is optional.

To test, extract into a fresh folder, set RIKO_DATA_DIR to an empty temporary folder, launch Riko.exe, and inspect http://127.0.0.1:8765/health for the version, model and connection. Send two related messages, close Riko and verify the packaged processes exit.

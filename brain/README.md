# Riko brain

The Windows release starts the local Python service and its own CPU Ollama runtime. The default model downloads from GitHub at first launch and stays in the local cache. To choose a different model, follow the [model switching guide](../docs/PACKAGING.md#change-models).

For development, install requirements.txt in the repo virtual environment, run Ollama and pull `llama3.2:1b-instruct-q4_K_M`. Launch `python -m brain.run_silent` from the repo root. Visit http://127.0.0.1:8765/health to check the loaded profile and available models. Use RIKO_DATA_DIR for a disposable test profile.

The SQLite databases and user configuration live outside the app. The updater checks GitHub Releases. Conversations use the configured Ollama endpoint.

@echo off
setlocal
cd /d "%~dp0"
echo ================================================
echo   Riko AI - First-Time Developer Setup
echo ================================================
echo.

where /q py && (set "PY=py -3") || (set "PY=python")
echo [1/3] Creating Python virtual environment (.venv)...
%PY% -m venv .venv
if errorlevel 1 (
    echo ERROR: Python 3.10+ is required. Download from https://python.org
    pause
    exit /b 1
)

echo [2/3] Installing local AI brain dependencies...
".venv\Scripts\python.exe" -m pip install --quiet -r brain\requirements.txt
if errorlevel 1 (
    echo ERROR: Failed to install Python dependencies.
    pause
    exit /b 1
)

echo [3/3] Checking Ollama and default model (llama3.2:3b)...
set "OLLAMA_EXE=%LOCALAPPDATA%\Programs\Ollama\ollama.exe"
if not exist "%OLLAMA_EXE%" (
    where /q ollama && (set "OLLAMA_EXE=ollama") || (set "OLLAMA_EXE=")
)
if "%OLLAMA_EXE%"=="" (
    echo Ollama was not found. Install it from https://ollama.com then run:
    echo   ollama pull llama3.2:3b
) else (
    "%OLLAMA_EXE%" pull llama3.2:3b
)

echo.
echo Setup complete! Double-click Riko.vbs (or start_riko.bat) to launch.
echo Your personal save data, config.json, and books live privately in:
echo   %%USERPROFILE%%\Documents\Riko AI\
echo.
pause

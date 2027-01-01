"""Local OCR + Vision AI pipeline for illustrated books, diagrams, and manga pages.

Honest capability reporting:
- Detects whether the active Ollama model or any installed local Ollama model supports vision
  (e.g. qwen2.5vl, llama3.2-vision, moondream, llava, minicpm-v, gemma3).
- Detects local offline OCR availability (Windows built-in Windows.Media.Ocr or pytesseract/rapidocr).
- NEVER pretends a text-only model can see images: clearly reports what capabilities are active
  and caches every page's OCR + visual understanding by page SHA-256 so unchanged pages are
  never re-processed.
"""

import asyncio
import base64
from io import BytesIO
import json
import os
from pathlib import Path
import re
import subprocess
import time
from typing import Any, Dict, List, Optional, Tuple

import httpx
from PIL import Image

_OCR_CACHE: Optional[Tuple[bool, str]] = None
_CAPS_CACHE: Dict[Tuple[str, str, str], Tuple[float, Dict[str, Any]]] = {}
_CAPS_TTL_SEC = 60.0

# Well-known local Ollama vision-capable model family markers
VISION_MODEL_MARKERS = (
    "vision",
    "-vl",
    "vl:",
    "llava",
    "moondream",
    "minicpm-v",
    "bakllava",
    "gemma3",
    "pixtral",
    "internvl",
    "qwen2.5vl",
    "qwen3-vl",
)


def is_vision_model_name(name: str) -> bool:
    low = (name or "").strip().lower()
    if not low:
        return False
    # Exclude tiny text-only gemma3:1b
    if low.startswith("gemma3:1b"):
        return False
    return any(marker in low for marker in VISION_MODEL_MARKERS)


def _check_windows_ocr_available() -> bool:
    if os.name != "nt":
        return False
    try:
        r = subprocess.run(
            [
                "powershell.exe",
                "-NoProfile",
                "-Command",
                "[void][Windows.Media.Ocr.OcrEngine,Windows.Foundation,ContentType=WindowsRuntime]; "
                "$e=[Windows.Media.Ocr.OcrEngine]::TryCreateFromUserProfileLanguages(); "
                "if ($e) { 'OK' }",
            ],
            capture_output=True,
            text=True,
            timeout=5,
            creationflags=0x08000000,
        )
        return "OK" in (r.stdout or "")
    except Exception:
        return False


def detect_ocr_engine() -> Tuple[bool, str]:
    """Returns (ocr_available, engine_name), cached per process so low-end PCs never respawn probes."""
    global _OCR_CACHE
    if _OCR_CACHE is not None:
        return _OCR_CACHE
    try:
        import rapidocr_onnxruntime  # noqa: F401
        _OCR_CACHE = (True, "rapidocr")
        return _OCR_CACHE
    except ImportError:
        pass
    try:
        import pytesseract  # noqa: F401
        _OCR_CACHE = (True, "tesseract")
        return _OCR_CACHE
    except ImportError:
        pass
    if _check_windows_ocr_available():
        _OCR_CACHE = (True, "windows_ocr")
        return _OCR_CACHE
    _OCR_CACHE = (False, "none")
    return _OCR_CACHE


def run_local_ocr(image_path: Path, engine: str = "auto") -> str:
    """Runs offline OCR on an image page and returns extracted text (empty string if unavailable)."""
    if not image_path.is_file():
        return ""
    if engine == "auto":
        ok, engine = detect_ocr_engine()
        if not ok:
            return ""

    if engine == "rapidocr":
        try:
            from rapidocr_onnxruntime import RapidOCR
            ocr = RapidOCR()
            res, _ = ocr(str(image_path))
            if not res:
                return ""
            return "\n".join(str(item[1]).strip() for item in res if len(item) >= 2 and str(item[1]).strip())
        except Exception:
            return ""

    if engine == "tesseract":
        try:
            import pytesseract
            with Image.open(image_path) as im:
                return (pytesseract.image_to_string(im) or "").strip()
        except Exception:
            return ""

    if engine == "windows_ocr" and os.name == "nt":
        try:
            abs_str = str(image_path.resolve()).replace("'", "''")
            ps = (
                "Add-Type -AssemblyName System.Runtime.WindowsRuntime; "
                "$asTaskGeneric = ([System.WindowsRuntimeSystemExtensions].GetMethods() | "
                "Where-Object { $_.Name -eq 'AsTask' -and $_.GetParameters().Count -eq 1 -and $_.GetParameters()[0].ParameterType.Name -eq 'IAsyncOperation`1' })[0]; "
                "Function Await($WinRtTask, $ResultType) { "
                "  $asTask = $asTaskGeneric.MakeGenericMethod($ResultType); "
                "  $netTask = $asTask.Invoke($null, @($WinRtTask)); "
                "  $netTask.Wait(-1) | Out-Null; $netTask.Result "
                "}; "
                "[void][Windows.Storage.StorageFile,Windows.Storage,ContentType=WindowsRuntime]; "
                "[void][Windows.Graphics.Imaging.BitmapDecoder,Windows.Graphics.Imaging,ContentType=WindowsRuntime]; "
                "[void][Windows.Media.Ocr.OcrEngine,Windows.Foundation,ContentType=WindowsRuntime]; "
                f"$file = Await ([Windows.Storage.StorageFile]::GetFileFromPathAsync('{abs_str}')) ([Windows.Storage.StorageFile]); "
                "$stream = Await ($file.OpenAsync([Windows.Storage.FileAccessMode]::Read)) ([Windows.Storage.Streams.IRandomAccessStream]); "
                "$decoder = Await ([Windows.Graphics.Imaging.BitmapDecoder]::CreateAsync($stream)) ([Windows.Graphics.Imaging.BitmapDecoder]); "
                "$bitmap = Await ($decoder.GetSoftwareBitmapAsync()) ([Windows.Graphics.Imaging.SoftwareBitmap]); "
                "$ocr = [Windows.Media.Ocr.OcrEngine]::TryCreateFromUserProfileLanguages(); "
                "$res = Await ($ocr.RecognizeAsync($bitmap)) ([Windows.Media.Ocr.OcrResult]); "
                "Write-Output $res.Text"
            )
            r = subprocess.run(
                ["powershell.exe", "-NoProfile", "-Command", ps],
                capture_output=True,
                text=True,
                timeout=15,
                creationflags=0x08000000,
            )
            return (r.stdout or "").strip()
        except Exception:
            return ""

    return ""


async def detect_vision_capabilities(
    ollama_url: str,
    active_model: str,
    configured_vision_model: str = "",
    force_refresh: bool = False,
) -> Dict[str, Any]:
    """Honestly detects local vision-model and OCR capabilities (60s TTL cached for low CPU)."""
    cache_key = (ollama_url.rstrip("/"), active_model, configured_vision_model)
    now = time.monotonic()
    if not force_refresh and cache_key in _CAPS_CACHE:
        ts, cached_val = _CAPS_CACHE[cache_key]
        if now - ts < _CAPS_TTL_SEC:
            return cached_val

    ocr_ok, ocr_engine = await asyncio.to_thread(detect_ocr_engine)
    vision_model = ""
    active_supports_vision = is_vision_model_name(active_model)
    installed_models: List[str] = []

    # Probe Ollama for installed models (both active endpoint and optional personal Ollama on 11434)
    endpoints = [ollama_url.rstrip("/")]
    if "127.0.0.1:11434" not in endpoints[0]:
        endpoints.append("http://127.0.0.1:11434")

    vision_endpoint = ollama_url.rstrip("/")
    async with httpx.AsyncClient(timeout=2.5, trust_env=False) as client:
        for ep in endpoints:
            try:
                resp = await client.get(f"{ep}/api/tags")
                resp.raise_for_status()
                tags = [str(m.get("name", "")) for m in resp.json().get("models", []) if m.get("name")]
                for t in tags:
                    if t not in installed_models:
                        installed_models.append(t)
                    if configured_vision_model and t.lower() in (
                        configured_vision_model.lower(),
                        configured_vision_model.lower() + ":latest",
                    ):
                        vision_model = t
                        vision_endpoint = ep
                if not vision_model:
                    for t in tags:
                        if is_vision_model_name(t):
                            vision_model = t
                            vision_endpoint = ep
                            break
            except Exception:
                continue

        # Also inspect active model metadata via /api/show if unsure
        if not active_supports_vision and active_model:
            try:
                r = await client.post(f"{ollama_url.rstrip('/')}/api/show", json={"name": active_model})
                if r.status_code == 200:
                    caps = r.json().get("capabilities", [])
                    if isinstance(caps, list) and "vision" in [str(c).lower() for c in caps]:
                        active_supports_vision = True
                        if not vision_model:
                            vision_model = active_model
                            vision_endpoint = ollama_url.rstrip("/")
            except Exception:
                pass

    vision_available = bool(vision_model)
    if vision_available and ocr_ok:
        note = f"Vision AI ({vision_model}) + local OCR ({ocr_engine}) active for illustrated books & manga."
    elif vision_available:
        note = f"Vision AI ({vision_model}) active for illustrated books & manga."
    elif ocr_ok:
        note = (
            f"Text-only model ({active_model}) active with local OCR ({ocr_engine}). "
            "Install a local vision model in Ollama (e.g. `qwen2.5vl:3b` or `moondream`) for full manga/artwork scene understanding."
        )
    else:
        note = (
            f"Text-only model ({active_model}) active. "
            "Install a local vision model in Ollama (e.g. `qwen2.5vl:3b` or `moondream`) to let Riko visually read manga and illustrations."
        )

    result = {
        "vision_available": vision_available,
        "vision_model": vision_model,
        "vision_endpoint": vision_endpoint,
        "active_model": active_model,
        "active_model_supports_vision": active_supports_vision,
        "ocr_available": ocr_ok,
        "ocr_engine": ocr_engine,
        "status_note": note,
        "recommended_vision_models": ["qwen2.5vl:3b", "moondream", "llama3.2-vision"],
    }
    _CAPS_CACHE[cache_key] = (now, result)
    return result


def _encode_image_b64(image_path: Path, max_dim: int = 1024) -> str:
    with Image.open(image_path) as im:
        rgb = im.convert("RGB")
        rgb.thumbnail((max_dim, max_dim), Image.Resampling.LANCZOS)
        buf = BytesIO()
        rgb.save(buf, format="JPEG", quality=85)
        return base64.b64encode(buf.getvalue()).decode("ascii")


def load_page_cache(cache_file: Path) -> Dict[str, Any]:
    if not cache_file.is_file():
        return {}
    try:
        data = json.loads(cache_file.read_text(encoding="utf-8"))
        return data if isinstance(data, dict) else {}
    except Exception:
        return {}


def save_page_cache(cache_file: Path, data: Dict[str, Any]) -> None:
    cache_file.parent.mkdir(parents=True, exist_ok=True)
    tmp = cache_file.with_suffix(".tmp")
    tmp.write_text(json.dumps(data, indent=2), encoding="utf-8")
    tmp.replace(cache_file)


def _extract_character_names(text: str) -> List[str]:
    m = re.search(r"Characters\s*:\s*(.+)", text, re.I)
    if not m:
        return []
    raw = m.group(1).splitlines()[0]
    names = [n.strip(" .;-") for n in re.split(r"[,;/]", raw) if n.strip(" .;-")]
    return [n for n in names if 1 < len(n) < 36 and n.lower() not in ("none", "unknown", "n/a")][:10]


async def analyze_page_visual(
    image_path: Path,
    page_number: int,
    is_manga: bool,
    ocr_text: str,
    known_characters: List[str],
    vision_endpoint: str,
    vision_model: str,
) -> Tuple[str, List[str]]:
    """Uses a local Ollama vision model to visually understand a manga or illustrated book page."""
    if not vision_model or not image_path.is_file():
        return "", []

    b64 = _encode_image_b64(image_path)
    char_hint = (
        f"Previously seen characters in this book: {', '.join(known_characters[:12])}. "
        "Keep character names consistent if you recognize them.\n"
        if known_characters
        else ""
    )
    ocr_hint = f"OCR text hint from page:\n{ocr_text[:800]}\n" if ocr_text.strip() else ""

    if is_manga:
        prompt = (
            f"Analyze manga/comic page {page_number}. Read the panels in their natural order "
            "(right-to-left for manga if panel flow is right-to-left).\n"
            f"{char_hint}{ocr_hint}"
            "Give a concise, clear summary covering:\n"
            "1. Visual scene & panel-by-panel action (what is happening visually, expressions, setting).\n"
            "2. Speech bubbles & dialogue linked to who is speaking and which action it matches.\n"
            "3. End with one line: Characters: <comma-separated names or visual labels>"
        )
    else:
        prompt = (
            f"Analyze this illustration, diagram, map, chart, or page {page_number} from a book.\n"
            f"{char_hint}{ocr_hint}"
            "Describe what is shown visually (artwork, character appearances, maps/diagrams, charts/tables, "
            "or important scene details) concisely so a reader remembers it accurately.\n"
            "End with one line if characters appear: Characters: <comma-separated names>"
        )

    payload = {
        "model": vision_model,
        "messages": [{"role": "user", "content": prompt, "images": [b64]}],
        "stream": False,
        "options": {"temperature": 0.3, "num_predict": 260},
    }
    try:
        async with httpx.AsyncClient(timeout=60.0, trust_env=False) as client:
            resp = await client.post(f"{vision_endpoint.rstrip('/')}/api/chat", json=payload)
            resp.raise_for_status()
            summary = resp.json().get("message", {}).get("content", "").strip()
            chars = _extract_character_names(summary)
            return summary, chars
    except Exception:
        return "", []

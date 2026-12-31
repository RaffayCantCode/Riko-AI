"""Captures real live gameplay frames from Godot 4 and builds crisp animated GIFs for the README."""

from pathlib import Path
import shutil
import subprocess
import tempfile
from PIL import Image

REPO_ROOT = Path(__file__).resolve().parent.parent
MEDIA_DIR = REPO_ROOT / "docs" / "media"
MEDIA_DIR.mkdir(parents=True, exist_ok=True)
GODOT_EXE = r"C:\Users\Raffay\Downloads\Godot_v4.8-stable_win64.exe\Godot_v4.8-stable_win64_console.exe"


def capture_and_encode(mode: str, out_gif: Path, duration_ms: int = 65) -> None:
    with tempfile.TemporaryDirectory() as td:
        tmp = Path(td)
        cmd = [
            GODOT_EXE,
            "--path", str(REPO_ROOT / "game"),
            "--",
            f"--record-demo={mode}",
            f"--record-dir={tmp}",
        ]
        subprocess.run(cmd, check=True)

        frame_files = sorted(tmp.glob("f_*.png"))
        assert frame_files, f"No frames captured for {mode}"
        frames = [Image.open(f).convert("RGB").quantize(colors=128, method=Image.Quantize.MEDIANCUT) for f in frame_files]
        # Hold the final frame slightly longer for a pleasant loop pause
        durations = [duration_ms] * len(frames)
        durations[-1] = 1100

        frames[0].save(
            out_gif,
            save_all=True,
            append_images=frames[1:],
            duration=durations,
            loop=0,
            optimize=True,
        )
        size_kb = out_gif.stat().st_size / 1024.0
        print(f"Created {out_gif.name}: {len(frames)} frames, {size_kb:.1f} KB")


if __name__ == "__main__":
    capture_and_encode("chat", MEDIA_DIR / "riko-chat-demo.gif", duration_ms=60)
    capture_and_encode("world", MEDIA_DIR / "riko-world-demo.gif", duration_ms=65)

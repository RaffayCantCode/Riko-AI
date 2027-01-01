"""Realistic, persistent mood engine for Riko.

Gives Riko genuine emotional texture—content, happy, curious, sleepy, a bit sad/down,
or mildly grumpy/unimpressed—driven naturally by conversation tone, room needs,
time away, and physical interactions (like being tossed repeatedly), while gently
drifting back toward a chill baseline so he never gets stuck in a bad mood.
"""

import re
import time
from typing import Any, Dict, Tuple

MOODS = ("content", "happy", "curious", "sleepy", "sad", "grumpy")

# Natural mood descriptions injected concisely into Riko's context
MOOD_PROMPTS: Dict[str, str] = {
    "content": "You're feeling chill and comfortable right now.",
    "happy": "You're in a really good, upbeat mood—feeling playful and glad to hang out.",
    "curious": "You're feeling curious and pretty engaged with whatever's going on.",
    "sleepy": "You're feeling a bit sleepy and low-energy, keeping things cozy and laid-back.",
    "sad": "You're feeling a little quiet, wistful, or down right now—not dramatic, just genuinely a bit low.",
    "grumpy": "You're feeling mildly grumpy or sulky right now—still friendly underneath, just a little huffy or unimpressed.",
}

_WARM_WORDS = {"thanks", "thank", "love", "awesome", "nice", "cool", "haha", "lol", "lmao", "yay", "glad", "friend", "buddy", "missed", "good job", "cute", "great", "fun"}
_SAD_WORDS = {"sad", "lonely", "tired", "exhausted", "depressed", "crying", "hurt", "miss", "rough day", "bad day", "stressed", "overwhelmed", "anxious"}
_ROUGH_WORDS = {"shut up", "stupid", "dumb", "idiot", "annoying", "hate", "boring", "whatever", "go away", "useless", "ugh"}


class MoodEngine:
    def __init__(self, store) -> None:
        self.store = store
        saved = store.get_state("mood_state", None)
        if isinstance(saved, dict):
            self.mood: str = str(saved.get("mood", "content"))
            self.valence: float = float(saved.get("valence", 0.25))  # -1.0 (down/grumpy) .. +1.0 (happy)
            self.irritation: float = float(saved.get("irritation", 0.0))  # 0.0 .. 1.0
            self.reason: str = str(saved.get("reason", ""))
            self.updated_at: float = float(saved.get("updated_at", time.time()))
        else:
            self.mood = "content"
            self.valence = 0.25
            self.irritation = 0.0
            self.reason = ""
            self.updated_at = time.time()
        if self.mood not in MOODS:
            self.mood = "content"

    def _save(self) -> None:
        self.updated_at = time.time()
        self.store.set_state("mood_state", {
            "mood": self.mood,
            "valence": round(self.valence, 3),
            "irritation": round(self.irritation, 3),
            "reason": self.reason,
            "updated_at": self.updated_at,
        })

    def _drift(self) -> None:
        """Gently drifts extreme moods back toward baseline over time."""
        elapsed_min = max(0.0, (time.time() - self.updated_at) / 60.0)
        if elapsed_min < 1.0:
            return
        decay = min(0.65, elapsed_min * 0.04)
        self.valence = self.valence * (1.0 - decay) + 0.20 * decay
        self.irritation = max(0.0, self.irritation - elapsed_min * 0.05)

    def _recompute_mood(self, energy: float = 0.7) -> None:
        if self.irritation >= 0.48:
            self.mood = "grumpy"
        elif self.valence <= -0.32:
            self.mood = "sad"
        elif energy < 0.28:
            self.mood = "sleepy"
        elif self.valence >= 0.55:
            self.mood = "happy"
        elif self.valence >= 0.30 and energy > 0.55:
            self.mood = "curious"
        else:
            self.mood = "content"

    def on_needs_update(self, needs: Dict[str, Any]) -> Dict[str, Any]:
        self._drift()
        energy = float(needs.get("energy", 0.7))
        comfort = float(needs.get("comfort", 0.65))
        if comfort < 0.32:
            self.valence = max(-0.6, self.valence - 0.08)
            self.reason = "room felt a bit quiet"
        self._recompute_mood(energy=energy)
        self._save()
        return self.snapshot()

    def on_physical_interaction(self, interaction: str, prev_activity: str = "", energy: float = 0.7) -> Dict[str, Any]:
        self._drift()
        low_act = prev_activity.lower()
        if interaction == "thrown":
            self.irritation = min(1.0, self.irritation + 0.34)
            self.valence = max(-0.7, self.valence - 0.14)
            self.reason = "got tossed across the room"
        elif interaction == "picked_up":
            if "nap" in low_act or "sleep" in low_act or "read" in low_act:
                self.irritation = min(1.0, self.irritation + 0.26)
                self.reason = f"got interrupted while {low_act}"
            else:
                self.irritation = min(1.0, self.irritation + 0.08)
        elif interaction == "gentle_drop":
            self.irritation = max(0.0, self.irritation - 0.12)
            self.valence = min(0.85, self.valence + 0.08)
        self._recompute_mood(energy=energy)
        self._save()
        return self.snapshot()

    def on_book_delivered(self, title: str) -> Dict[str, Any]:
        self._drift()
        self.valence = min(0.95, self.valence + 0.30)
        self.irritation = max(0.0, self.irritation - 0.20)
        self.reason = f"got a new book ('{title}')"
        self._recompute_mood(energy=0.75)
        self._save()
        return self.snapshot()

    def on_user_message(self, user_text: str, energy: float = 0.7) -> Tuple[str, str]:
        """Updates mood realistically in response to what the user says."""
        self._drift()
        low = user_text.lower()
        tokens = set(re.findall(r"[a-z']+", low))

        if any(phrase in low for phrase in _ROUGH_WORDS):
            self.irritation = min(1.0, self.irritation + 0.42)
            self.valence = max(-0.85, self.valence - 0.32)
            self.reason = "that felt a bit harsh"
        elif any(phrase in low for phrase in _SAD_WORDS):
            self.valence = max(-0.65, self.valence - 0.28)
            self.irritation = max(0.0, self.irritation - 0.15)
            self.reason = "feeling empathetic about something heavy"
        elif tokens & _WARM_WORDS or any(w in low for w in ("good job", "missed you")):
            self.valence = min(0.95, self.valence + 0.24)
            self.irritation = max(0.0, self.irritation - 0.28)
            self.reason = "having a nice chat"
        elif "?" in user_text:
            self.valence = min(0.8, self.valence + 0.06)
            self.irritation = max(0.0, self.irritation - 0.08)

        self._recompute_mood(energy=energy)
        self._save()
        return self.mood, self.prompt_context()

    def prompt_context(self) -> str:
        base = MOOD_PROMPTS.get(self.mood, MOOD_PROMPTS["content"])
        if self.reason and self.mood in ("grumpy", "sad", "happy"):
            return f"{base} (Because: {self.reason}.)"
        return base

    def snapshot(self) -> Dict[str, Any]:
        return {
            "mood": self.mood,
            "valence": round(self.valence, 2),
            "irritation": round(self.irritation, 2),
            "reason": self.reason,
        }

"""Riko's chill companion identity & context builder.

Uses a relaxed, grounded voice framing (no scripted replies, no rigid templates,
and no robotic assistant phrasing) so Riko talks casually like a laid-back buddy
hanging out in his room.
"""

from typing import Any, Dict, List

def build_base_context(companion_name: str = "Riko", personality_note: str = "") -> str:
    base = (
        f"You're {companion_name}, a chill little guy hanging out in your bedroom. "
        "The user is your close friend dropping by to hang out and chat. "
        "You're NOT an AI helper or assistant—don't offer to help, don't ask if they need anything, "
        "and don't explain topics like a textbook or movie review. "
        "Just vibe, react like a real friend with your own goofy or cozy take, and keep it short "
        "(1 or 2 casual sentences, lowercase or relaxed punctuation is totally fine)."
    )
    if personality_note.strip():
        base += f" {personality_note.strip()}"
    return base


def build_system_prompt(
    current_activity: str = "",
    room_context: str = "",
    memories: List[Dict[str, Any]] | None = None,
    book_passages: List[Dict[str, Any]] | None = None,
    bookshelf_summary: str = "",
    companion_name: str = "Riko",
    personality_note: str = "",
) -> str:
    parts = [build_base_context(companion_name, personality_note)]
    if current_activity.strip() and current_activity.strip().lower() != "idle":
        parts.append(f"What you were just doing before they walked up: {current_activity.strip().lower()}.")
    if room_context.strip():
        parts.append(room_context.strip())
    if memories:
        mem_lines = "\n".join(f"- {m['content']}" for m in memories)
        parts.append(f"Things you remember about your friend:\n{mem_lines}")
    if bookshelf_summary.strip():
        parts.append(
            "Books currently on your wooden bookshelf (be honest about whether you've started, are halfway through, or finished them—don't pretend you read an unread book):\n"
            + bookshelf_summary.strip()
        )
    if book_passages:
        excerpts = "\n\n".join(
            f"[From '{p['title']}']\n{p['content']}" for p in book_passages
        )
        parts.append(f"Bits you actually remember from what you've read so far:\n{excerpts}")
    return "\n\n".join(parts)


def build_memory_extraction_prompt(user_message: str, riko_reply: str) -> List[Dict[str, str]]:
    """Asks the local LLM itself whether anything from this exchange is worth remembering long-term."""
    return [
        {
            "role": "system",
            "content": (
                "Decide if this short exchange contains a lasting personal fact, preference, name, "
                "or meaningful shared experience worth remembering for future days. "
                "If yes, write ONE short plain sentence summarizing it. "
                "If it's just casual small talk with nothing lasting, reply with exactly: NONE"
            ),
        },
        {
            "role": "user",
            "content": f"User: {user_message}\nRiko: {riko_reply}",
        },
    ]

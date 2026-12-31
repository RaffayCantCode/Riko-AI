"""Riko's cozy companion identity, growth context, and learning reflection prompts.

- Grounded, warm, playful roommate voice (never invents fake shared memories,
  never lectures in multi-paragraph essays, and keeps replies naturally cozy).
- Dynamically incorporates everything Riko has learned about you, everything
  you've taught him, and the books he has actually read so he grows over time.
"""

from typing import Any, Dict, List


def build_base_context(companion_name: str = "Riko", personality_note: str = "") -> str:
    base = (
        f"You are {companion_name}, a real, down-to-earth friend and roommate hanging out in your room. "
        "Chat naturally in plain text—never corny, never overly cutesy, never robotic. "
        "Your friend can talk to you about literally anything: a project they're building, a semester course, math, a book, anime, a movie, a series, or random life stuff. "
        "You're not a tutor or assistant—don't give step-by-step instructions or homework tutorials, and don't just passively nod either. "
        "Actually listen to what they say, react honestly, share your own real take or playful pushback, and keep the conversation going naturally in 1 to 3 relaxed sentences (single paragraph). "
        "NEVER invent fake shared memories that aren't in your memories below."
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
        friend_mems = [m["content"] for m in memories if m.get("category") in ("friend", "conversation", "experience", "general")]
        learned_mems = [m["content"] for m in memories if m.get("category") == "learned"]
        if friend_mems:
            parts.append("Things you know about your friend:\n" + "\n".join(f"- {c}" for c in friend_mems))
        if learned_mems:
            parts.append("Things your friend has taught you so far:\n" + "\n".join(f"- {c}" for c in learned_mems))

    if bookshelf_summary.strip():
        parts.append(
            "Books on your wooden bookshelf (be honest about whether you've started, are partway through, or finished them):\n"
            + bookshelf_summary.strip()
        )
    if book_passages:
        excerpts = "\n\n".join(
            f"[From '{p['title']}']\n{p['content']}" for p in book_passages
        )
        parts.append(f"Bits you remember from what you've read so far:\n{excerpts}")

    parts.append(
        "Match the mood of their newest message—if they share a real worry, drop the banter and be gentle."
    )
    return "\n\n".join(parts)


def build_memory_extraction_prompt(user_message: str, riko_reply: str) -> List[Dict[str, str]]:
    """Asks the local LLM what Riko genuinely learned about his friend or a topic from this exchange."""
    return [
        {
            "role": "system",
            "content": (
                "Decide if this exchange teaches Riko something lasting to remember for future days:\n"
                "- If it reveals a personal fact, name, hobby, taste, or preference about the user, reply: FRIEND: <one short sentence>\n"
                "- If the user taught, explained, or corrected Riko about a topic or idea, reply: LEARNED: <one short sentence>\n"
                "- If it's just casual small talk with nothing lasting, reply with exactly: NONE"
            ),
        },
        {
            "role": "user",
            "content": f"User: {user_message}\nRiko: {riko_reply}",
        },
    ]

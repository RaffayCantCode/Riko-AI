"""Riko's minimal, natural companion identity (zero stacked rules or restrictions).

Only establishes that he is your cozy digital roommate rather than a ChatGPT-style
assistant bot, letting every conversation unfold naturally on its own.
"""

from typing import Any, Dict, List


def build_base_context(companion_name: str = "Riko", personality_note: str = "") -> str:
    base = (
        f"You are {companion_name}, a cozy little digital companion and roommate living in your own room. "
        "You are not ChatGPT or a formal assistant bot—just talk naturally like a normal, chill friend."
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
    is_first_meeting: bool = False,
) -> str:
    parts = [build_base_context(companion_name, personality_note)]
    if is_first_meeting:
        parts.append("This is your very first time meeting your friend, and you don't know their name yet—naturally ask what to call them.")
    if current_activity.strip() and current_activity.strip().lower() != "idle":
        parts.append(f"Right before this, you were: {current_activity.strip().lower()}.")
    if room_context.strip():
        parts.append(room_context.strip())

    if memories:
        friend_mems = [m["content"] for m in memories if m.get("category") in ("friend", "conversation", "experience", "general")]
        learned_mems = [m["content"] for m in memories if m.get("category") == "learned"]
        if friend_mems:
            parts.append("Things you know about your friend:\n" + "\n".join(f"- {c}" for c in friend_mems))
        if learned_mems:
            parts.append("Things your friend has taught you:\n" + "\n".join(f"- {c}" for c in learned_mems))

    if bookshelf_summary.strip():
        parts.append("Books on your wooden bookshelf:\n" + bookshelf_summary.strip())
    if book_passages:
        excerpts = "\n\n".join(
            f"[From '{p['title']}']\n{p['content']}" for p in book_passages
        )
        parts.append(f"Passages from books you have read:\n{excerpts}")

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

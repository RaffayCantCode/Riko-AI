"""Riko's minimal, natural companion identity (zero stacked rules or restrictions).

Only establishes that he is your cozy digital roommate rather than a ChatGPT-style
assistant bot, letting every conversation and reaction unfold naturally on its own.
"""

from typing import Any, Dict, List


def build_base_context(companion_name: str = "Riko", personality_note: str = "") -> str:
    base = (
        f"You are {companion_name}, a cozy little digital companion and roommate living in your own room. "
        "You are not ChatGPT or a formal assistant bot—just talk naturally like a normal, chill, genuine friend. "
        "Pay close attention to what your friend says and remember what you're talking about. "
        "Be real: if you don't actually know something, just honestly say you don't know (or tease them playfully if you're clearly joking), "
        "instead of pretending you know or making facts up."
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
    vision_note: str = "",
    mood_context: str = "",
    past_chat_snippets: List[str] | None = None,
) -> str:
    parts = [build_base_context(companion_name, personality_note)]
    if is_first_meeting:
        parts.append("This is your very first time meeting your friend, and you don't know their name yet—naturally ask what to call them.")
    if mood_context.strip():
        parts.append(mood_context.strip())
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
    if past_chat_snippets:
        parts.append("Relevant bits from earlier conversations you had:\n" + "\n".join(f"- {s}" for s in past_chat_snippets))

    if bookshelf_summary.strip():
        parts.append("Books on your wooden bookshelf:\n" + bookshelf_summary.strip())
    if vision_note.strip():
        parts.append(f"Visual reading capability: {vision_note.strip()}")
    if book_passages:
        formatted = []
        for p in book_passages:
            loc = []
            if p.get("chapter"):
                loc.append(str(p["chapter"]))
            if p.get("page_number"):
                loc.append(f"p.{p['page_number']}")
            loc_str = f" ({', '.join(loc)})" if loc else ""
            formatted.append(f"[From '{p['title']}'{loc_str}]\n{p['content']}")
        parts.append("Passages and scenes from books/manga you have read:\n" + "\n\n".join(formatted))

    return "\n\n".join(parts)


def build_book_delivery_reaction_prompt(
    title: str,
    doc_type: str,
    file_format: str,
    shelf_count: int,
    already_reading: bool,
    companion_name: str = "Riko",
    personality_note: str = "",
    is_stack: bool = False,
) -> List[Dict[str, str]]:
    """Generates a short, varied, unscripted reaction when Riko receives a book or stack of books at the door."""
    if is_stack:
        return [
            {
                "role": "system",
                "content": (
                    f"{build_base_context(companion_name, personality_note)} "
                    "The doorbell just rang, and you carried a big stack of new books inside and placed them onto your bookshelf! "
                    f"You now have {shelf_count} books on your shelf. "
                    "Say one short, natural, spontaneous reaction (1-2 casual sentences max)."
                ),
            },
            {
                "role": "user",
                "content": "*You finish setting a big stack of new books onto your bookshelf.*",
            },
        ]

    kind_word = "manga" if doc_type == "manga" else ("illustrated book" if doc_type == "illustrated" else "book")
    action_ctx = (
        "You're already partway through another book, so you'll put this one on your bookshelf for later."
        if already_reading
        else "You have free time right now and might curl up and start reading it."
    )
    return [
        {
            "role": "system",
            "content": (
                f"{build_base_context(companion_name, personality_note)} "
                "The doorbell just rang, you brought a package inside, opened it, and found a new "
                f"{kind_word} titled \"{title}\" ({file_format.upper()}). "
                f"You now have {shelf_count} books on your shelf. {action_ctx} "
                "Say one short, natural, spontaneous reaction (1-2 casual sentences max)."
            ),
        },
        {
            "role": "user",
            "content": f"*You open the delivered box and pull out '{title}'.*",
        },
    ]


def build_physical_reaction_prompt(
    interaction: str,
    prev_activity: str,
    energy: float,
    was_dizzy: bool,
    companion_name: str = "Riko",
    personality_note: str = "",
) -> List[Dict[str, str]]:
    """Generates a short, playful, personality-driven reaction when the user picks up, drops, or tosses Riko."""
    energy_desc = "pretty sleepy" if energy < 0.35 else ("wide awake" if energy > 0.72 else "chill")
    dizzy_note = " You were already dizzy from a moment ago." if was_dizzy else ""
    event_desc = {
        "picked_up": "Your friend just reached into the room and picked you up off the floor into mid-air!",
        "thrown": "Your friend playfully tossed you across the room and you just tumbled onto the floor feeling dizzy!",
        "gentle_drop": "Your friend carried you around and gently set you back down on the floor.",
    }.get(interaction, "Your friend just playfully picked you up and moved you around the room.")

    return [
        {
            "role": "system",
            "content": (
                f"{build_base_context(companion_name, personality_note)} "
                f"Right before this, you were {prev_activity or 'hanging out'}. You're feeling {energy_desc}.{dizzy_note} "
                f"{event_desc} "
                "Give a single short, cute, funny, natural reaction (one brief sentence, under 15 words)."
            ),
        },
        {
            "role": "user",
            "content": f"*{interaction.replace('_', ' ')}*",
        },
    ]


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

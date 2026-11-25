"""Temporary Codex event parser for MemPalace 3.12.0.

Based on MemPalace PR #2233, revision 87c0f2a7dd51045b19302667932352ec9bf605ce.
Remove this backport after an official release passes the same capture tests.
Only canonical conversation events are read. Tool output and reasoning are excluded.
"""

import json


def content_text(content):
    """Preserve ordered text spans, including Codex's text and Text variants."""
    if not isinstance(content, list):
        return ""
    parts = []
    for block in content:
        text = block.get("text") if isinstance(block, dict) else block
        if isinstance(text, str):
            parts.append(text)
    return "\n".join(parts)


def event_turn(entry):
    """Return one user or assistant turn from either supported event schema."""
    if not isinstance(entry, dict) or entry.get("type") != "event_msg":
        return None
    payload = entry.get("payload")
    if not isinstance(payload, dict):
        return None
    kind = payload.get("type")
    if not isinstance(kind, str):
        return None
    role = {"user_message": "user", "agent_message": "assistant"}.get(kind)
    if role:
        text = payload.get("message", "")
        return (role, text) if isinstance(text, str) else None
    if kind != "item_completed" or not isinstance(payload.get("item"), dict):
        return None
    item = payload["item"]
    kind = item.get("type")
    role = (
        {"UserMessage": "user", "AgentMessage": "assistant"}.get(kind)
        if isinstance(kind, str)
        else None
    )
    text = content_text(item.get("content"))
    return (role, text) if role and text.strip() else None


def codex_messages(content):
    """Read canonical turns without duplicating response_item context records."""
    messages = []
    has_session_meta = False
    for line in content.splitlines():
        try:
            entry = json.loads(line)
        except json.JSONDecodeError:
            continue
        if not isinstance(entry, dict):
            continue
        has_session_meta |= entry.get("type") == "session_meta"
        turn = event_turn(entry)
        if turn is not None and turn[1].strip():
            messages.append((turn[0], turn[1].strip()))
    return messages if has_session_meta and len(messages) >= 2 else []

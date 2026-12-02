#!/usr/bin/env python3
"""Claude Code hook script that sends task summaries to ntfy."""

import json
import os
import re
import socket
import sys
import urllib.error
import urllib.request
from pathlib import Path


CONFIG_PATH = Path.home() / ".config" / "ntfy" / "claude.env"


def load_env_file(path: Path) -> None:
    if not path.is_file():
        return
    try:
        for raw_line in path.read_text(encoding="utf-8").splitlines():
            line = raw_line.strip()
            if not line or line.startswith("#") or "=" not in line:
                continue
            key, value = line.split("=", 1)
            key = key.strip()
            value = value.strip()
            if len(value) >= 2 and value[0] == value[-1] and value[0] in ("'", '"'):
                value = value[1:-1]
            os.environ.setdefault(key, value)
    except OSError:
        pass


def extract_from_transcript(transcript_path: str) -> str:
    if not transcript_path:
        return ""
    path = Path(transcript_path).expanduser()
    if not path.is_file():
        return ""
    try:
        lines = path.read_text(encoding="utf-8", errors="replace").splitlines()
    except OSError:
        return ""

    for line in reversed(lines):
        line = line.strip()
        if not line:
            continue
        try:
            entry = json.loads(line)
        except json.JSONDecodeError:
            continue

        msg = entry.get("message") if isinstance(entry, dict) else None
        if not isinstance(msg, dict) or msg.get("role") != "assistant":
            continue

        content = msg.get("content")
        if isinstance(content, str) and content.strip():
            return content
        if isinstance(content, list):
            parts = [
                block.get("text", "")
                for block in content
                if isinstance(block, dict) and block.get("type") == "text"
            ]
            text = "\n".join(p.strip() for p in parts if p and p.strip())
            if text:
                return text
    return ""


def summarize_text(text: str, max_chars: int) -> str:
    if not text:
        return ""
    # Replace fenced code blocks with a compact marker
    text = re.sub(r"```[\s\S]*?```", "[code]", text)
    # Strip markdown links [label](url) -> label
    text = re.sub(r"\[([^\]]+)\]\([^)]+\)", r"\1", text)
    # Strip heading markers, bold/italic/code punctuation
    text = re.sub(r"(?m)^\s{0,3}#{1,6}\s+", "", text)
    text = re.sub(r"[`*_~]+", "", text)
    # Collapse excessive blank lines and horizontal whitespace
    text = re.sub(r"[ \t]+", " ", text)
    text = re.sub(r"\n{2,}", "\n", text).strip()

    if len(text) <= max_chars:
        return text

    truncated = text[: max_chars - 1].rstrip()
    # Prefer breaking at a sentence or word boundary
    last_space = truncated.rfind(" ")
    if last_space > max_chars // 2:
        truncated = truncated[:last_space].rstrip(" ,;:-")
    return truncated + "…"


def send_notification(
    url: str,
    topic: str,
    title: str,
    message: str,
    tags: list[str],
    priority: int,
    token: str = "",
) -> None:
    payload = json.dumps(
        {
            "topic": topic,
            "title": title,
            "message": message,
            "tags": tags,
            "priority": priority,
        }
    ).encode("utf-8")

    headers = {"Content-Type": "application/json"}
    if token:
        headers["Authorization"] = f"Bearer {token}"

    req = urllib.request.Request(
        url.rstrip("/") + "/",
        data=payload,
        headers=headers,
        method="POST",
    )
    with urllib.request.urlopen(req, timeout=3):
        pass


def main() -> int:
    load_env_file(CONFIG_PATH)

    ntfy_url = os.environ.get("NTFY_URL", "http://127.0.0.1:2586")
    ntfy_topic = os.environ.get("NTFY_TOPIC", "claude")
    ntfy_token = os.environ.get("NTFY_TOKEN", "")
    try:
        max_chars = int(os.environ.get("NTFY_MAX_CHARS", "350"))
    except ValueError:
        max_chars = 350

    host = socket.gethostname()

    if "--test" in sys.argv[1:]:
        try:
            send_notification(
                url=ntfy_url,
                topic=ntfy_topic,
                title=f"Claude test · {host}",
                message="Test notification from claude-ntfy. If you see this on your phone, you're all set!",
                tags=["white_check_mark"],
                priority=3,
                token=ntfy_token,
            )
            print(f"Sent test notification to {ntfy_url}/{ntfy_topic}")
            return 0
        except Exception as exc:
            print(f"Failed to send test notification to {ntfy_url}/{ntfy_topic}: {exc}", file=sys.stderr)
            return 1

    raw = sys.stdin.read().strip()
    if not raw:
        return 0
    try:
        data = json.loads(raw)
    except json.JSONDecodeError:
        return 0

    event = data.get("hook_event_name", "")
    cwd = data.get("cwd", "")
    project = os.path.basename(cwd.rstrip("/")) if cwd else "Claude"

    if event == "Notification":
        notif_type = data.get("notification_type", "")
        # idle_prompt repeats the Stop notification ~60s later while Claude waits; skip it.
        if notif_type == "idle_prompt":
            return 0
        raw_title = (data.get("title") or "").strip()
        title = f"{raw_title} · {project} ({host})" if raw_title else f"Claude needs input · {project} ({host})"
        message = summarize_text(data.get("message") or "Waiting for your input.", max_chars)
        tags = ["warning"] if notif_type == "permission_prompt" else ["bell"]
        priority = 4
    else:
        # Stop (or any fallback event)
        raw_msg = data.get("last_assistant_message") or ""
        if not raw_msg.strip():
            raw_msg = extract_from_transcript(data.get("transcript_path") or "")
        message = summarize_text(raw_msg, max_chars) or "Task finished."
        title = f"Claude done · {project} ({host})"
        tags = ["white_check_mark"]
        priority = 3

    try:
        send_notification(
            url=ntfy_url,
            topic=ntfy_topic,
            title=title,
            message=message,
            tags=tags,
            priority=priority,
            token=ntfy_token,
        )
    except (urllib.error.URLError, OSError):
        # Never block or fail Claude Code if ntfy is temporarily unreachable
        pass

    return 0


if __name__ == "__main__":
    raise SystemExit(main())

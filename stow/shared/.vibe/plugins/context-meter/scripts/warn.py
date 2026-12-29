"""Append a Context window warning to the tool result past 200k tokens."""

import json
import os
import sys
from pathlib import Path

LIMIT = 200_000


def warning(payload: dict, data_dir: Path) -> str | None:
    if payload.get("parent_session_id"):
        return None  # subagent turn; the main session's meter warns
    session_id = payload.get("session_id")
    if not session_id:
        return None
    state_file = data_dir / f"{session_id}.json"
    try:
        state = json.loads(state_file.read_text())
    except (OSError, ValueError):
        return None
    total = state.get("input_tokens", 0) + state.get("output_tokens", 0)
    if total < LIMIT or state.get("warned"):
        return None
    state["warned"] = True
    tmp = state_file.with_suffix(".tmp")
    tmp.write_text(json.dumps(state))
    tmp.replace(state_file)
    return f"Context window: {round(total / 1000)}k tokens used, past {LIMIT // 1000}k."


def main() -> None:
    try:
        payload = json.load(sys.stdin)
        note = warning(payload, Path(os.environ["PLUGIN_DATA"]) / "context-meter")
    except Exception:  # noqa: BLE001
        note = None  # fail silent
    if note:
        print(
            json.dumps(
                {
                    "system_message": note,
                    "hook_specific_output": {"additional_context": note},
                }
            )
        )


if __name__ == "__main__":
    main()

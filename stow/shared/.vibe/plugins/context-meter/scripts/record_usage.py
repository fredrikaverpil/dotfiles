"""Record the model call's token usage for the context meter's warning hook."""

import json
import os
import sys
from pathlib import Path


def state_dir() -> Path:
    return Path(os.environ["PLUGIN_DATA"]) / "context-meter"


def record(payload: dict, data_dir: Path) -> None:
    usage = payload.get("usage") or {}
    input_tokens = usage.get("input_tokens") or 0
    output_tokens = usage.get("output_tokens") or 0
    if not input_tokens:
        return
    state_file = data_dir / f"{payload['session_id']}.json"
    warned = False
    try:
        warned = bool(json.loads(state_file.read_text()).get("warned"))
    except (OSError, ValueError):
        pass
    state = {
        "input_tokens": input_tokens,
        "output_tokens": output_tokens,
        "warned": warned,
    }
    tmp = state_file.with_suffix(".tmp")
    tmp.write_text(json.dumps(state))
    tmp.replace(state_file)


def main() -> None:
    try:
        payload = json.load(sys.stdin)
        data_dir = state_dir()
        data_dir.mkdir(parents=True, exist_ok=True)
        record(payload, data_dir)
    except Exception:  # noqa: BLE001
        return  # fail silent: a hook error must not noise the session


if __name__ == "__main__":
    main()

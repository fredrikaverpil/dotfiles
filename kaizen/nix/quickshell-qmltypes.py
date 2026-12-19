"""Drop placeholder types from Quickshell's .qmltypes, in place.

Each module's .qmltypes declares the core types it uses as empty opaque
components, which qmllint takes for the real types. Removes every opaque
component whose name a non-opaque component in the tree also declares.

Usage: quickshell-qmltypes.py QML_DIR
"""

import pathlib
import re
import sys

# A top-level component, up to the next one or the file's closing brace.
COMPONENT = re.compile(
    r"^    Component \{.*?(?=^    Component \{|^\}\s*\Z)", re.DOTALL | re.MULTILINE
)
NAME = re.compile(r'name: "([^"]+)"')


def name(block: str) -> str | None:
    match = NAME.search(block)
    return match.group(1) if match else None


def is_opaque(block: str) -> bool:
    return "isTypeOpaque: true" in block


def main() -> None:
    root = pathlib.Path(sys.argv[1])
    files = {path: path.read_text() for path in root.rglob("*.qmltypes")}
    real = {
        name(block)
        for text in files.values()
        for block in COMPONENT.findall(text)
        if not is_opaque(block)
    }
    real.discard(None)

    def keep(match: re.Match[str]) -> str:
        block = match.group(0)
        return "" if is_opaque(block) and name(block) in real else block

    for path, text in files.items():
        stripped = COMPONENT.sub(keep, text)
        if stripped != text:
            path.write_text(stripped)


if __name__ == "__main__":
    main()

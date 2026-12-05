#!/usr/bin/env python3
"""Structural checks for the Swift sources when no compiler is available.

This is a lint, not a build. It catches the mistakes that actually happen when
editing without Xcode - unbalanced delimiters, a type referenced but never
declared, a type declared twice - and says so plainly instead of pretending the
code compiles.

    check_structure.py JailbreakLab
"""

from __future__ import annotations

import re
import sys
from pathlib import Path

DECLARATION = re.compile(
    r"^\s*(?:(?:public|internal|private|fileprivate|package|final|open)\s+)*"
    r"(?:struct|class|enum|protocol|actor|typealias)\s+([A-Z]\w+)",
    re.MULTILINE,
)
REFERENCE = re.compile(r"\b([A-Z]\w+)\.(?:run|probe|summary|layout|requirements|root|window|reason|provider|hardwareIdentifier)\b")


def strip_noise(source: str) -> str:
    """Drop string literals and comments so their contents cannot unbalance us.

    Strings are removed first: a URL literal such as `"https://host"` contains
    `//`, and stripping comments first would cut the literal in half and let the
    quote matcher swallow the code after it.
    """
    source = re.sub(r'"(?:\\.|[^"\\])*"', '""', source)
    source = re.sub(r"/\*.*?\*/", "", source, flags=re.DOTALL)
    source = re.sub(r"//[^\n]*", "", source)
    return source


def balance(path: Path, text: str) -> list[str]:
    problems = []
    pairs = {")": "(", "]": "[", "}": "{"}
    stack = []
    for index, char in enumerate(text):
        if char in "([{":
            stack.append(char)
        elif char in pairs:
            if not stack or stack[-1] != pairs[char]:
                problems.append(f"{path.name}: '{char}' at offset {index} closes nothing")
                return problems
            stack.pop()
    if stack:
        problems.append(f"{path.name}: unclosed {stack}")
    return problems


def main(argv: list[str]) -> int:
    external: set[str] = set()
    positional = []
    for index, argument in enumerate(argv):
        if argument == "--external" and index + 1 < len(argv):
            external = {name.strip() for name in argv[index + 1].split(",") if name.strip()}
        elif not argument.startswith("--") and (index == 0 or argv[index - 1] != "--external"):
            positional.append(argument)

    root = Path(positional[0] if positional else "JailbreakLab")
    files = sorted(root.glob("*.swift"))
    if not files:
        print(f"error: no .swift files under {root}", file=sys.stderr)
        return 1

    problems: list[str] = []
    declared: dict[str, str] = {}

    for path in files:
        text = strip_noise(path.read_text(encoding="utf-8"))
        problems.extend(balance(path, text))
        for name in DECLARATION.findall(text):
            if name in declared:
                problems.append(f"{name} declared twice: {declared[name]} and {path.name}")
            declared[name] = path.name

    referenced = set()
    for path in files:
        referenced.update(REFERENCE.findall(strip_noise(path.read_text(encoding="utf-8"))))
    known = {"UIDevice", "Task", "FileManager", "Data"} | external
    for name in sorted(referenced - set(declared) - known):
        problems.append(f"{name} is referenced but never declared (pass --external if it lives in a package)")

    print(f"{len(files)} files, {len(declared)} types: {', '.join(sorted(declared))}")
    if problems:
        for problem in problems:
            print(f"  FAIL {problem}")
        return 1
    print("structure: OK (delimiters balanced, every referenced type declared)")
    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))

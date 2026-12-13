#!/usr/bin/env python3
"""Print files as one Antigravity PreInvocation system message per turn.

Antigravity runs PreInvocation hooks before every model call in a turn, and an
injected system message stays in the conversation. So the files go in only on
the turn's first call. Protojson leaves out a zero invocationNum, so a missing
value means the first call. Antigravity reads the JSON this prints on stdout.
"""

import json
from pathlib import Path
import sys


def first_call(event):
    return not isinstance(event, dict) or event.get("invocationNum", 0) == 0


def main(paths):
    try:
        event = json.load(sys.stdin)
    except ValueError:
        event = None
    if not first_call(event):
        print("{}")
        return
    text = "".join(Path(path).read_text(encoding="utf-8") for path in paths)
    print(json.dumps({"injectSteps": [{"systemMessage": {"systemMessage": text}}]}))


if __name__ == "__main__":
    main(sys.argv[1:])

#!/usr/bin/env python3
"""Removes the anker-display hooks from a Claude Code settings file, keeping everything else.
A copy is written next to it first."""
import json, os, shutil, sys

path = sys.argv[1] if len(sys.argv) > 1 else os.path.expanduser("~/.claude/settings.json")
if not os.path.exists(path):
    sys.exit(0)
with open(path) as f:
    data = json.load(f)
removed = 0
hooks = data.get("hooks", {})
for event in list(hooks):
    kept = []
    for entry in hooks[event]:
        own = [h for h in entry.get("hooks", []) if "anker-display" not in h.get("command", "")]
        removed += len(entry.get("hooks", [])) - len(own)
        if own:
            kept.append({**entry, "hooks": own})
    if kept:
        hooks[event] = kept
    else:
        del hooks[event]
if removed:
    shutil.copy(path, path + ".before-anker-uninstall")
    with open(path, "w") as f:
        json.dump(data, f, indent=2, ensure_ascii=False)
print(f"removed {removed} hooks")

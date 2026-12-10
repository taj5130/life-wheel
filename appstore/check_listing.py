#!/usr/bin/env python3
"""Checks the lengths in listing.md against App Store Connect's limits."""
import os, re
text = open(os.path.join(os.path.dirname(__file__), "listing.md"), encoding="utf-8").read()
def block(title):
    m = re.search(r"\*\*" + re.escape(title) + r"[^*]*\*\*\n\n(.+?)\n\n(?:\*\*|##)", text, re.S)
    return m.group(1).strip()
def row(name):
    return re.search(r"\| " + re.escape(name) + r" \| (.+?) \|", text).group(1).strip()
checks = [("Name", row("Name (30)"), 30), ("Subtitle", row("Subtitle (30)"), 30),
          ("Promotional text", block("Promotional text (170)"), 170),
          ("Description", block("Description (4000)"), 4000), ("Keywords", block("Keywords (100)"), 100)]
ok = True
for name, value, limit in checks:
    n = len(value); ok &= n <= limit
    print(f"{'OK ' if n <= limit else 'TOO LONG'} {name}: {n}/{limit}")
raise SystemExit(0 if ok else 1)

"""Print visible text nodes from a uiautomator dump."""

import re
import sys

path = sys.argv[1]
text = open(path, encoding="utf-8").read()
print("bytes", len(text))
for match in re.finditer(r"<node [^>]*>", text):
    node = match.group(0)
    label = re.search(r'text="([^"]*)"', node)
    desc = re.search(r'content-desc="([^"]*)"', node)
    bounds = re.search(r'bounds="([^"]*)"', node)
    shown = (label.group(1) if label else "") or (desc.group(1) if desc else "")
    if shown and bounds:
        print(f"{bounds.group(1)} | {shown}")

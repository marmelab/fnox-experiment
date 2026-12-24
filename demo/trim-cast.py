#!/usr/bin/env python3
"""Shortens an asciinema recording without dropping any frame, so the terminal UI still draws right.

    demo/trim-cast.py IN OUT [--target SECONDS] [--hold PATTERN=SECONDS]... [--end PATTERN]
                             [--highlight TEXT]...

--target   total length to aim for (default 10)
--hold     pause on the first frame whose output contains PATTERN (repeatable)
--start    drop everything before the first frame that contains PATTERN
--end      drop everything after the last frame that contains PATTERN, plus a short final pause
--highlight  black on yellow for TEXT wherever it shows, even when colour codes split it (repeatable)
"""
import argparse
import json
import re

parser = argparse.ArgumentParser()
parser.add_argument("src")
parser.add_argument("dst")
parser.add_argument("--target", type=float, default=10.0)
parser.add_argument("--hold", action="append", default=[])
parser.add_argument("--start")
parser.add_argument("--end")
parser.add_argument("--highlight", action="append", default=[])
args = parser.parse_args()

MARK = "\x1b[30;43m"
SGR = r"(?:\x1b\[[0-9;]*m)*"


def highlight(text, needle):
    # Colour codes may sit between any two characters: allow them, and put the mark back after each.
    pattern = re.compile(SGR.join(re.escape(c) for c in needle))
    def mark(match):
        return MARK + re.sub(r"(\x1b\[[0-9;]*m)", lambda m: m.group(1) + MARK, match.group(0)) + "\x1b[39;49m"
    return pattern.sub(mark, text)

lines = open(args.src, encoding="utf-8").read().splitlines()
header, events = lines[0], [json.loads(line) for line in lines[1:] if line.startswith("[")]

if args.start:
    first = next(i for i, e in enumerate(events) if args.start in e[2])
    events = events[first:]

if args.end:
    last = max(i for i, e in enumerate(events) if args.end in e[2])
    events = events[: last + 1]

holds = {}
for item in args.hold:
    pattern, seconds = item.rsplit("=", 1)
    first = next(i for i, e in enumerate(events) if pattern in e[2])
    holds[first] = float(seconds)

# Gaps between frames, longest ones capped so that spinners and thinking time shrink most.
gaps = [0.0] + [min(events[i][0] - events[i - 1][0], 0.5) for i in range(1, len(events))]
held = sum(holds.values()) + 1.0  # one second on the last frame
scale = max(args.target - held, 1.0) / max(sum(gaps), 0.001)

out, clock = [], 0.0
for i, event in enumerate(events):
    clock += gaps[i] * scale
    text = event[2]
    for needle in args.highlight:
        text = highlight(text, needle)
    out.append([round(clock, 6), event[1], text])
    clock += holds.get(i, 0.0)
out.append([round(clock + 1.0, 6), "o", ""])

with open(args.dst, "w", encoding="utf-8") as f:
    f.write(header + "\n")
    for event in out:
        f.write(json.dumps(event, ensure_ascii=False) + "\n")
print(f"{args.dst}: {out[-1][0]:.1f}s, {len(out)} frames (was {events[-1][0]:.1f}s)")

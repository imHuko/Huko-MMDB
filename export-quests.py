#!/usr/bin/env python3
"""Export mm_quests.db to the static JSON files that quests.html / quest.html read.

The SQLite file is NOT published. Run this script again after the db changes:

    python export-quests.py

Output:
  quests/index.json   list of all quests (one short array per quest)
  quests/q/NNNN.json  full detail, one file per 100 quest numbers
"""

import json
import os
import sqlite3

HERE = os.path.dirname(os.path.abspath(__file__))
DB = os.path.join(HERE, "mm_quests.db")
OUT = os.path.join(HERE, "quests")
BUCKET = 100

con = sqlite3.connect(DB)
con.row_factory = sqlite3.Row


def clean(text):
    if text is None:
        return ""
    return " ".join(str(text).split())


# The hints table is deliberately not exported: its text came from another
# site. Player comments on the website live in Supabase (quest_comments).
phases = {}
phase_count = {}
for row in con.execute(
    "SELECT quest_number, phase_number, description FROM phases ORDER BY quest_number, phase_number"
):
    phases.setdefault(row["quest_number"], []).append(
        {"n": row["phase_number"], "d": clean(row["description"])}
    )
    phase_count[row["quest_number"]] = phase_count.get(row["quest_number"], 0) + 1

os.makedirs(os.path.join(OUT, "q"), exist_ok=True)

index = []
buckets = {}
for row in con.execute(
    "SELECT number, name, qm, min_lvl, max_lvl, minutes, description FROM quests ORDER BY number"
):
    n = row["number"]
    name = clean(row["name"])
    qm = clean(row["qm"])
    lo = row["min_lvl"] if row["min_lvl"] is not None else 0
    hi = row["max_lvl"] if row["max_lvl"] is not None else 0
    mins = row["minutes"] if row["minutes"] is not None else 0
    # n, name, quest master, min level, max level, minutes, phase count
    index.append([n, name, qm, lo, hi, mins, phase_count.get(n, 0)])
    buckets.setdefault((n // BUCKET) * BUCKET, {})[str(n)] = {
        "n": n,
        "name": name,
        "qm": qm,
        "lo": lo,
        "hi": hi,
        "min": mins,
        "d": clean(row["description"]),
        "p": phases.get(n, []),
    }

with open(os.path.join(OUT, "index.json"), "w", encoding="utf-8") as f:
    json.dump(index, f, ensure_ascii=False, separators=(",", ":"))

for start, data in buckets.items():
    path = os.path.join(OUT, "q", "%04d.json" % start)
    with open(path, "w", encoding="utf-8") as f:
        json.dump(data, f, ensure_ascii=False, separators=(",", ":"))

print("%d quests, %d phases, %d files" % (len(index), sum(phase_count.values()), len(buckets) + 1))

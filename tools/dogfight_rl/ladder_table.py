"""Table of ladder runs (OUT files of godot/ladder.gd named <prefix>_<seat>_<setting>.json):
  python ladder_table.py /scratch/L human camper expert
One row per seat and setting: matches won per level (of N), and in total."""
import json
import os
import sys

prefix = sys.argv[1]
names = ["Club", "Pro", "Ace", "Unfair"]
print("%-7s %-6s  %s  total   flags" % ("seat", "pilots", " ".join("L%-2d" % i for i in range(1, 11))))
for seat in sys.argv[2:]:
    for d in range(4):
        path = "%s_%s_%d.json" % (prefix, seat, d)
        if not os.path.exists(path):
            continue
        j = json.load(open(path))
        by = {}
        for r in j["results"]:
            by.setdefault(r["level"], []).append(r["won"])
        cells = " ".join("%d/%d" % (sum(by[k]), len(by[k])) for k in sorted(by))
        tot = sum(sum(v) for v in by.values())
        n = sum(len(v) for v in by.values())
        print("%-7s %-6s  %s  %2d/%d  %s" % (seat, names[d], cells, tot, n, {k: v for k, v in j["flags"].items() if v}))

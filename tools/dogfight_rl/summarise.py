"""Table of real-game duel results (the OUT files of godot/duel.gd).
  python summarise.py /scratch/duels_*.json
A match is a net win / loss as the arena scored it; "on the clock" counts those decided by time."""
import json
import sys
from collections import OrderedDict

by = OrderedDict()
flags = {}
usec = []
notes = []
for path in sys.argv[1:]:
    d = json.load(open(path))
    for k, v in d["flags"].items():
        flags[k] = flags.get(k, 0) + v
    usec.append(d["usec_per_decision"])
    notes += d.get("stuck_notes", [])
    for r in d["results"]:
        by.setdefault(r["foe"], []).append(r)
m = lambda rows, k: sum(r[k] for r in rows) / len(rows)
print("%-9s %3s %5s %5s %6s %7s %5s %6s %6s %5s %5s %5s %5s %5s %5s %5s" % ("foe", "n", "wins", "loss", "clock", "rounds", "time", "dealt", "taken", "acc", "f.acc", "aim", "floor", "still", "alt", "speed") + "  shots/min-in-sight  idle-in-sight  knocks  f.knocks")
tot = []
for foe, rows in by.items():
    tot += rows
    n = len(rows)
    w = sum(r["net_won"] for r in rows)
    clock = sum(r["reason"] != "rounds" for r in rows)
    print("%-9s %3d %5d %5d %6d %3d:%-3d %5.0f %6.0f %6.0f %4.0f%% %4.0f%% %5.2f %5.2f %5.2f %5.1f %5.1f" % (
        foe, n, w, n - w, clock, sum(r["net_rounds"] for r in rows), sum(r["foe_rounds"] for r in rows), m(rows, "time"), m(rows, "foe_damage_taken"), m(rows, "net_damage_taken"),
        100.0 * sum(r["net_hits"] for r in rows) / max(sum(r["net_shots"] for r in rows), 1), 100.0 * sum(r["foe_hits"] for r in rows) / max(sum(r["foe_shots"] for r in rows), 1),
        m(rows, "aim_frac"), m(rows, "floor_frac"), m(rows, "still_frac"), m(rows, "alt"), m(rows, "speed"))
          + ("  %6.0f %12.0f%%" % (60.0 * sum(r["shots_los"] for r in rows) / max(sum(r["los_s"] for r in rows), 1e-6), 100.0 * sum(r["idle_los_s"] for r in rows) / max(sum(r["los_s"] for r in rows), 1e-6)) if "shots_los" in rows[0] else "") + "  %6.1f %7.1f" % (m(rows, "bumps"), m(rows, "foe_bumps")))
n = len(tot)
if n:
    if "shots_los" in tot[0]:
        print("ALL: accuracy %.0f%%, clock-decided %.0f%%, shots/min in sight %.0f, idle share of time in sight %.0f%%, time in sight %.0f%%" % (
            100.0 * sum(r["net_hits"] for r in tot) / max(sum(r["net_shots"] for r in tot), 1), 100.0 * sum(r["reason"] != "rounds" for r in tot) / n,
            60.0 * sum(r["shots_los"] for r in tot) / max(sum(r["los_s"] for r in tot), 1e-6), 100.0 * sum(r["idle_los_s"] for r in tot) / max(sum(r["los_s"] for r in tot), 1e-6),
            100.0 * sum(r["los_s"] for r in tot) / max(sum(r["fight_s"] for r in tot), 1e-6)))
    print("ALL: knocks per match %.1f (opponents %.1f), aim-mode share %.2f" % (m(tot, "bumps"), m(tot, "foe_bumps"), m(tot, "aim_frac")))
    if "net_pickups" in tot[0]:
        print("ALL: pickups taken per match: net %.2f, opponent %.2f" % (m(tot, "net_pickups"), m(tot, "foe_pickups")))
    print("%-9s %3d %5d %5d %6d %3d:%-3d %5.0f" % ("ALL", n, sum(r["net_won"] for r in tot), n - sum(r["net_won"] for r in tot), sum(r["reason"] != "rounds" for r in tot),
                                               sum(r["net_rounds"] for r in tot), sum(r["foe_rounds"] for r in tot), m(tot, "time")))
if tot and "net_marshalled" in tot[0]:
    print("net backed off a wedge %d times, marshalled to a pad %d times (club pilots marshalled %d times) in %d matches" % (
        sum(r["net_unstuck"] for r in tot), sum(r["net_marshalled"] for r in tot), sum(r["foe_marshalled"] for r in tot), n))
print("flags", flags, " decision cost avg %.0f us" % (sum(usec) / max(len(usec), 1)))
for x in notes[:12]:
    print("  stuck:", x)

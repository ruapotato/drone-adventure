"""Results tables from godot/duel.gd's OUT files (real-game duels).
  python eval_table.py label=/scratch/a.json [label=/scratch/b.json ...]
One row per (file, opponent): matches, wins by knockouts ("rounds"), results on the clock split into leads and
ties (the arena gives a tied clock to the pilot that is not in the seat: those are not wins), rounds for and
against, median round and match length, accuracy, share of the fight with the opponent in sight, pickups,
aim mode, gun overheated, knocks and stuck flags per match, and what a decision cost.
"""
import json
import statistics
import sys

hdr = "%-26s %-9s %3s %4s %5s %4s %7s %6s %6s %5s %5s %5s %5s %5s %6s %6s" % ("run", "foe", "n", "KO-W", "clk+/=/-", "KO-L", "rounds", "rnd s", "match", "acc%", "los%", "pk/m", "aim%", "hot%", "knock", "stuck") + "  nav: times/match, % of fight"
print(hdr)
for arg in sys.argv[1:]:
    label, path = arg.split("=", 1)
    d = json.load(open(path))
    foes = []
    for r in d["results"]:
        if r["foe"] not in foes:
            foes.append(r["foe"])
    for foe in foes + (["ALL"] if len(foes) > 1 else []):
        rs = [r for r in d["results"] if foe in (r["foe"], "ALL")]
        n = len(rs)
        ko_w = sum(1 for r in rs if r["reason"] == "rounds" and r["net_rounds"] > r["foe_rounds"])
        ko_l = sum(1 for r in rs if r["reason"] == "rounds" and r["net_rounds"] < r["foe_rounds"])
        cl = [r for r in rs if r["reason"] != "rounds"]
        c_w = sum(1 for r in cl if r["net_rounds"] > r["foe_rounds"])
        c_t = sum(1 for r in cl if r["net_rounds"] == r["foe_rounds"])
        c_l = len(cl) - c_w - c_t
        rl = []
        for r in rs:
            prev = 0.0
            for t, _, _ in r.get("rounds_log", []):
                rl.append(t - prev)
                prev = t
        sh = sum(r["net_shots"] for r in rs)
        fight = sum(r["fight_s"] for r in rs)
        w = lambda k: sum(r[k] * r["fight_s"] for r in rs) / max(fight, 1e-6)
        print("%-26s %-9s %3d %4d %2d/%d/%-2d %4d %3d:%-3d %6.0f %6.0f %5.0f %5.0f %5.1f %5.0f %5.1f %6.1f %6s" % (
            label, foe, n, ko_w, c_w, c_t, c_l, ko_l, sum(r["net_rounds"] for r in rs), sum(r["foe_rounds"] for r in rs), statistics.median(rl) if rl else float("nan"),
            statistics.median(r["time"] for r in rs), 100.0 * sum(r["net_hits"] for r in rs) / max(sh, 1), 100.0 * w("los_frac"), sum(r["net_pickups"] for r in rs) / n, 100.0 * w("aim_frac"),
            100.0 * w("hot_frac") if "hot_frac" in rs[0] else float("nan"), sum(r["bumps"] for r in rs) / n, ("%d" % d["flags"]["stuck"]) if foe in ("ALL", foes[0]) and (foe == "ALL" or len(foes) == 1) else "") + ("   %4.1f %4.1f%%" % (sum(r.get("nav_n", 0) for r in rs) / n, 100.0 * sum(r.get("nav_s", 0.0) for r in rs) / max(fight, 1e-6))))
    print("%-26s decisions %d: %.0f us average, max %d us, %s over 3 ms; marshalled to a pad %d times, backed off a wedge %d times" % (
        label, d.get("decisions", 0), d["usec_per_decision"], d["usec_max"], d.get("slow_decisions", "?"), sum(r["net_marshalled"] for r in d["results"]), sum(r["net_unstuck"] for r in d["results"])))

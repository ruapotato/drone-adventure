#!/usr/bin/env python3
"""Why did the club pilots lose? Reads the dogfight match log.
usage: summarise.py [folder holding dogfight_telemetry.jsonl]   (default: this game's Godot user folder)
Local files only; nothing is sent anywhere."""
import json, os, sys, glob, collections
d = sys.argv[1] if len(sys.argv) > 1 else os.path.expanduser("~/.local/share/godot/app_userdata/Drone Adventure")
path = os.path.join(d, "dogfight_telemetry.jsonl")
if not os.path.exists(path):
    sys.exit("no log at " + path)
M = [json.loads(l) for l in open(path) if l.strip()]
DIFF = ["Club", "Pro", "Ace", "Unfair"]
print("%d matches in %s (%d traces in dogfight_traces/)" % (len(M), path, len(glob.glob(os.path.join(d, "dogfight_traces", "*.json")))))
won = sum(1 for m in M if m["won"])
print("player won %d of %d\n" % (won, len(M)))
# the player
P = [m["player"] for m in M]
T = sum(m["length"] for m in M) or 1.0
def tot(k): return sum(p[k] for p in P)
print("PLAYER  rounds %d, hit rate %.0f %%, damage dealt %.0f / taken %.0f, knockouts %d, knocked out %d" % (tot("rounds"), 100.0 * tot("hits") / max(tot("rounds"), 1), tot("damage_dealt"), tot("damage_taken"), tot("knockouts"), tot("falls")))
print("        typical range when firing %.1f m, average speed %.1f m/s, in a pilot's sight %.0f %% of the time, in aim mode %.0f %% of the time" % (
    sum(p["avg_range"] * p["rounds"] for p in P) / max(tot("rounds"), 1), sum(p["avg_speed"] * m["length"] for p, m in zip(P, M)) / T,
    100.0 * tot("sight_time") / T, 100.0 * tot("aim_time") / T))
ttk = [t for p in P for t in p["ttk"]]
if ttk:
    ttk.sort()
    print("        time to knock a pilot out from the first hit: median %.1f s (fastest %.1f, slowest %.1f)" % (ttk[len(ttk) // 2], ttk[0], ttk[-1]))
H = [h for m in M for h in m["hits_on_player"]]
if H:
    print("        was hit %d times: %.0f %% while hovering (under 1.5 m/s), %.0f %% while in aim mode, at %.1f m on average" % (
        len(H), 100.0 * sum(1 for h in H if h["hovering"]) / len(H), 100.0 * sum(1 for h in H if h["player_aim"]) / len(H), sum(h["range"] for h in H) / len(H)))
print()
# per pilot
by = collections.defaultdict(list)
for m in M:
    for p in m["pilots"]:
        by[p["name"]].append((m, p))
for name, rows in sorted(by.items()):
    ps = [p for _, p in rows]
    t = sum(m["length"] for m, _ in rows) or 1.0
    r = sum(p["rounds"] for p in ps)
    deaths = [dd for p in ps for dd in p["deaths"]]
    print("%s  (%d matches, settings: %s)" % (name, len(rows), ", ".join(sorted(set(DIFF[min(m["difficulty"], 3)] for m, _ in rows)))))
    print("   fired %d rounds (%.1f a minute), hit rate %.0f %%, damage dealt %.0f, taken %.0f; knocked the player out %d times, went down %d times" % (
        r, 60.0 * r / t, 100.0 * sum(p["hits"] for p in ps) / max(r, 1), sum(p["damage_dealt"] for p in ps), sum(p["damage_taken"] for p in ps), sum(p["knockouts"] for p in ps), len(deaths)))
    pk = sum(p["peeks"] for p in ps)
    print("   peeks %d: %d fired, %d cut short; first round %.2f s after sighting; in sight of the player %.0f %% of the time, in aim mode %.0f %%; average speed %.1f m/s" % (
        pk, sum(p["peeks_fired"] for p in ps), sum(p["peeks_cut"] for p in ps), sum(p["first_round"] for p in ps) / max(len(ps), 1),
        100.0 * sum(p["sight_time"] for p in ps) / t, 100.0 * sum(p["aim_time"] for p in ps) / t, sum(p["avg_speed"] for p in ps) / max(len(ps), 1)))
    if deaths:
        n = len(deaths)
        aim = sum(1 for x in deaths if x["aim_mode"])
        still = sum(1 for x in deaths if x["speed"] < 1.5)
        look = sum(1 for x in deaths if x["looking_at_player"])
        zero = sum(1 for x in deaths if x["rounds_this_life"] == 0)
        ph = collections.Counter(x["phase"].split("/")[-1] if x["phase"].split("/")[1] == "peek" else x["phase"].split("/")[1] for x in deaths)
        print("   WHY IT LOST: %d knockouts at %.1f m on average; %d%% while in aim mode, %d%% while nearly still, %d%% while looking at the player, %d%% without having fired a round that life; median time from first hit to down %.1f s" % (
            n, sum(x["range"] for x in deaths) / n, 100 * aim // n, 100 * still // n, 100 * look // n, 100 * zero // n, sorted(x["ttk"] for x in deaths)[n // 2]))
        print("   what it was doing when it went down: " + ", ".join("%s x%d" % (k, v) for k, v in ph.most_common()))
        for x in deaths[:6]:
            print("     - t=%.0fs: %s at %.1f m, %s, %.1f m/s, shot came from %d degrees off its nose, had fired %d rounds, down %.1f s after the first hit" % (
                x["t"], "in aim mode" if x["aim_mode"] else "flying", x["range"], x["phase"], x["speed"], x["shot_off_nose_deg"], x["rounds_this_life"], x["ttk"]))
    print()

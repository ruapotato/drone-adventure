"""Figures for the write-up.
  python plots.py curves /scratch/run1/log.jsonl out.png
  python plots.py tracks /scratch/duels.json out.png      (TRAJ=k logs from godot/duel.gd)
"""
import json
import sys
import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
from matplotlib.patches import Rectangle
from consts import Consts

BLUE, ORANGE, AQUA, YELLOW, MAGENTA, GREEN = "#257de0", "#f47230", "#00b894", "#f2a600", "#ee7fac", "#008a17"
INK, DIM, GRID = "#191919", "#666666", "#e6e6e6"
plt.rcParams.update({"font.size": 9, "axes.edgecolor": DIM, "axes.labelcolor": DIM, "xtick.color": DIM, "ytick.color": DIM, "text.color": INK,
                     "axes.spines.top": False, "axes.spines.right": False, "axes.grid": True, "grid.color": GRID, "grid.linewidth": 0.6})


def smooth(xs, k=15):
    out, acc = [], []
    for x in xs:
        acc.append(x)
        acc = acc[-k:]
        out.append(sum(acc) / len(acc))
    return out


def curves(path, out):
    rows = [json.loads(l) for l in open(path)]
    h = [r["hours"] for r in rows]
    fig, ax = plt.subplots(2, 2, figsize=(11, 6.5), constrained_layout=True)
    a = ax[0][0]
    for nm, col, lab in (("bot1", BLUE, "turret"), ("bot2", ORANGE, "strafer"), ("bot3", AQUA, "chaser"), ("bot4", YELLOW, "peeker")):
        pts = [(r["hours"], r["per"][nm]["win"]) for r in rows if nm in r["per"] and r["per"][nm]["n"] >= 20]
        if pts:
            a.plot([p[0] for p in pts], smooth([p[1] for p in pts]), color=col, lw=2, label=lab)
    a.set_title("Win rate against the scripted sim pilots", loc="left")
    a.set_ylim(0, 1)
    a.legend(frameon=False, ncol=4, loc="lower right")
    a = ax[0][1]
    pts = [(r["hours"], r["per"]["league"]["win"], r["per"]["league"]["loss"]) for r in rows if "league" in r["per"] and r["per"]["league"]["n"] >= 20]
    if pts:
        a.plot([p[0] for p in pts], smooth([p[1] for p in pts]), color=BLUE, lw=2, label="rounds won")
        a.plot([p[0] for p in pts], smooth([p[2] for p in pts]), color=ORANGE, lw=2, label="rounds lost")
    a.set_title("Against the league of its own past versions (training matches)", loc="left")
    a.set_ylim(0, 1)
    a.legend(frameon=False, ncol=2, loc="upper right")
    a = ax[1][0]
    a.plot(h, smooth([r["aim_frac"] for r in rows]), color=BLUE, lw=2, label="share of time in aim mode")
    a.plot(h, smooth([r["fire_frac"] for r in rows]), color=ORANGE, lw=2, label="share of time on the trigger")
    acc = [(r["hours"], sum(p["acc"] * p["n"] for p in r["per"].values()) / max(sum(p["n"] for p in r["per"].values()), 1)) for r in rows if r["per"]]
    a.plot([p[0] for p in acc], smooth([p[1] for p in acc]), color=AQUA, lw=2, label="share of rounds that hit")
    a.set_title("How it uses the gun", loc="left")
    a.set_ylim(0, 1)
    a.set_xlabel("hours of training")
    a.legend(frameon=False, loc="upper right")
    a = ax[1][1]
    a.plot(h, [r["pool"] for r in rows], color=BLUE, lw=2)
    a.set_title("League size (frozen past versions)", loc="left")
    a.set_xlabel("hours of training")
    for r0, r1 in zip(rows, rows[1:]):
        if r1["stage"] != r0["stage"]:
            for row in ax:
                for a in row:
                    a.axvline(r1["hours"], color=DIM, lw=0.8, ls=":")
            ax[0][0].text(r1["hours"], 0.52 - 0.08 * r1["stage"], " stage %d" % r1["stage"], color=DIM, va="top", fontsize=8)
    fig.savefig(out, dpi=130)
    print("wrote", out)


def tracks(path, out):
    d = json.load(open(path))
    c = Consts()
    T = d["traj"][:6]
    n = len(T)
    cols = min(n, 3)
    rws = (n + cols - 1) // cols
    fig, ax = plt.subplots(rws, cols, figsize=(6.2 * cols, 4.4 * rws), squeeze=False)
    fig.subplots_adjust(left=0.01, right=0.99, top=0.94, bottom=0.08, wspace=0.03, hspace=0.18)
    for i, tr in enumerate(T):
        a = ax[i // cols][i % cols]
        a.grid(False)
        for b in c.geo["solid"]:
            sx, sy, sz = b["size"]
            if sy > 11 or b["c"][1] < 0 or b["c"][1] - sy / 2 > 9.0 or max(sx, sz) > 30:
                continue                                     # the shell and the roof beams
            if abs(b["bx"][0] - 1) > 1e-3:
                a.plot([b["c"][0]], [b["c"][2]], marker="s", ms=2, color="#bbbbbb")
                continue
            a.add_patch(Rectangle((b["c"][0] - sx / 2, b["c"][2] - sz / 2), sx, sz, facecolor="#dddddd", edgecolor="#bbbbbb", lw=0.5))
        a.add_patch(Rectangle((-20, -12), 40, 24, fill=False, edgecolor=DIM, lw=1))
        rows = tr["rows"]
        nx, nz = [r[2] for r in rows], [r[4] for r in rows]
        fx, fz = [r[10] for r in rows], [r[12] for r in rows]
        a.plot(fx, fz, color=ORANGE, lw=1.0, alpha=0.8, label=tr["foe"])
        a.plot(nx, nz, color=BLUE, lw=1.0, alpha=0.9, label="The Net")
        sh = [r for r in rows if r[7] == 1 and r[8] == 1]
        a.scatter([r[2] for r in sh], [r[4] for r in sh], s=5, color=INK, zorder=3, label="Net firing, target in sight")
        am = [r for r in rows if r[6] == 1]
        a.scatter([r[2] for r in am], [r[4] for r in am], s=10, facecolors="none", edgecolors=AQUA, lw=0.5, zorder=2, label="Net in aim mode")
        a.set_xlim(-21, 21)
        a.set_ylim(-13, 13)
        a.set_aspect("equal")
        a.set_title("vs %s (seed %d), %.0f s, top view" % (tr["foe"], tr["seed"], rows[-1][0] if rows else 0), loc="left")
        a.set_xticks([])
        a.set_yticks([])
        if i == 0:
            a.legend(frameon=False, fontsize=8, loc="upper left", ncol=4, bbox_to_anchor=(0.0, -0.01))
    for j in range(n, rws * cols):
        ax[j // cols][j % cols].axis("off")
    fig.savefig(out, dpi=120)
    print("wrote", out)


def tracks_venue(path, out, venue="gym", n=6):
    """Top views of the first tracked matches of a duel.gd OUT file in any venue: the net's path coloured by
    height (the manor has four storeys), the opponent's in orange, dots where the net fired with a target in sight."""
    from consts import venue_json
    d = json.load(open(path))
    g = Consts(venue_json(venue)).geo
    hx, hy, hz = g["half"]
    T = [t for t in d["traj"] if t["rows"]][:n]
    cols = min(len(T), 3)
    rws = (len(T) + cols - 1) // cols
    fig, ax = plt.subplots(rws, cols, figsize=(6.4 * cols, 6.4 * hz / hx * rws + 0.9 * rws), squeeze=False)
    fig.subplots_adjust(left=0.01, right=0.99, top=0.95, bottom=0.06, wspace=0.03, hspace=0.16)
    for i, tr in enumerate(T):
        a = ax[i // cols][i % cols]
        a.grid(False)
        for b in g["solid"]:
            sx, sy, sz = b["size"]
            if abs(b["bx"][0] - 1) > 1e-3 or sy < 1.0 or sx * sz > 0.25 * hx * hz or abs(b["c"][0]) > hx or abs(b["c"][2]) > hz:
                continue                                     # floors, the shell, hoops
            a.add_patch(Rectangle((b["c"][0] - sx / 2, b["c"][2] - sz / 2), sx, sz, facecolor="#dddddd", edgecolor="none"))
        a.add_patch(Rectangle((-hx, -hz), 2 * hx, 2 * hz, fill=False, edgecolor=DIM, lw=1))
        rows = tr["rows"]
        a.plot([r[10] for r in rows], [r[12] for r in rows], color=ORANGE, lw=0.8, alpha=0.7, label=tr["foe"])
        sc = a.scatter([r[2] for r in rows], [r[4] for r in rows], c=[r[3] for r in rows], cmap="viridis", vmin=0, vmax=hy, s=2.5, label="the net (colour: height)")
        sh = [r for r in rows if r[7] == 1 and r[8] == 1]
        a.scatter([r[2] for r in sh], [r[4] for r in sh], s=7, color=INK, zorder=3, marker="x", lw=0.6, label="net firing, target in sight")
        a.set_xlim(-hx - 1, hx + 1)
        a.set_ylim(-hz - 1, hz + 1)
        a.set_aspect("equal")
        los = sum(r[8] for r in rows) / max(len(rows), 1)
        a.set_title("%s: vs %s (seed %d), %.0f s, in sight %.0f%%" % (venue, tr["foe"], tr["seed"], rows[-1][0], 100 * los), loc="left", fontsize=9)
        a.set_xticks([])
        a.set_yticks([])
        if i == 0:
            a.legend(frameon=False, fontsize=8, loc="upper left", ncol=3, bbox_to_anchor=(0.0, -0.01))
    for j in range(len(T), rws * cols):
        ax[j // cols][j % cols].axis("off")
    fig.savefig(out, dpi=110)
    print("wrote", out)


if __name__ == "__main__":
    {"curves": curves, "tracks": tracks, "tracks_venue": tracks_venue}[sys.argv[1]](*sys.argv[2:])

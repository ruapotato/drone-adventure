"""Replays a stick log exported from the game (godot/export_traj.gd) through flight.py
and reports how far the simulator drifts from the real airframe.
  python validate_flight.py /path/traj.json [window_seconds ...]
Open loop from the start, and in windows restarted from the game's state."""
import json
import math
import sys
import torch
from consts import Consts
import flight as F

torch.set_default_dtype(torch.float64)


def load(path):
    rows = json.load(open(path))["rows"]
    t = lambda k: torch.tensor([r[k] for r in rows])
    R = torch.stack([t("bx"), t("by"), t("bz")], -1)
    return {"p": t("p"), "v": t("v"), "w": t("w"), "R": R, "mt": t("mt"), "cam": t("cam"), "ax": t("ax"), "gun": t("gun")}


def run(c, log, start, n):
    """Simulate n ticks from row `start`; returns per-tick errors against the log."""
    s = {"p": log["p"][start:start + 1].clone(), "v": log["v"][start:start + 1].clone(), "w": log["w"][start:start + 1].clone(),
         "R": log["R"][start:start + 1].clone(), "mt": log["mt"][start:start + 1].clone(), "cam": log["cam"][start:start + 1].clone(),
         "wash_t": torch.zeros(1)}
    errs = []
    for i in range(start, start + n):
        ax = log["ax"][i:i + 1]
        force = F.flight_step(c, s, ax[:, :4], ax[:, 4] > 0.5)
        F.integrate(c, s, force)
        j = i + 1
        if j >= log["p"].shape[0]:
            break
        dR = s["R"][0].T @ log["R"][j]
        ang = math.degrees(math.acos(max(-1.0, min(1.0, (dR.trace().item() - 1.0) / 2.0))))
        gd = F.gun_dir(c, s)[0]
        errs.append([(s["p"][0] - log["p"][j]).norm().item(), (s["v"][0] - log["v"][j]).norm().item(), ang,
                     (s["w"][0] - log["w"][j]).norm().item(), abs(s["mt"][0].item() - log["mt"][j].item()),
                     math.degrees(math.acos(max(-1.0, min(1.0, float((gd * log["gun"][j]).sum()))))) if False else 0.0])
    return torch.tensor(errs)


def main():
    c = Consts()
    log = load(sys.argv[1])
    n = log["p"].shape[0]
    # The log's propwash clock is not exported; windows restart it at 0, which only matters inside a wash.
    e = run(c, log, 0, n - 1)
    names = ["pos m", "vel m/s", "att deg", "angvel rad/s", "motor"]
    print("rows", n, " (%.1f s)" % (n / 60.0))
    print("one-tick error (each tick restarted from the game's state):")
    one = torch.cat([run(c, log, i, 1) for i in range(0, n - 1)])
    for k, nm in enumerate(names):
        print("  %-13s max %.3g  mean %.3g" % (nm, one[:, k].max().item(), one[:, k].mean().item()))
    for win in [float(a) for a in sys.argv[2:]] or [1.0, 3.0]:
        w = int(win * 60)
        worst = torch.zeros(5)
        mean = torch.zeros(5)
        k = 0
        for st in range(0, n - w - 1, max(w // 2, 1)):
            ee = run(c, log, st, w)
            worst = torch.maximum(worst, ee[:, :5].max(0).values)
            mean += ee[-1, :5]
            k += 1
        print("%.1f s windows (%d): end-of-window mean / worst-in-window" % (win, k))
        for i, nm in enumerate(names):
            print("  %-13s mean %.3g  max %.3g" % (nm, mean[i].item() / k, worst[i].item()))
    print("open loop over the whole %.0f s: final pos err %.3g m, max pos err %.3g m, max vel err %.3g m/s, max att err %.3g deg" % (
        n / 60.0, e[-1, 0].item(), e[:, 0].max().item(), e[:, 1].max().item(), e[:, 2].max().item()))


if __name__ == "__main__":
    main()

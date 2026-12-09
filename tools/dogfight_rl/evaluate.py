"""In the simulator: one policy against every scripted style and every league snapshot.
  python evaluate.py /scratch/run1/latest.pt [--banks mansion:2048] [--rules neon] [--episodes 2000] [--deterministic] [--out league.json]
Prints win / loss / clock-decision shares, damage, accuracy, and how the policy flies
(aim-mode share, speed, height, share of time below the target, time in sight)."""
import argparse
import json
import torch
from consts import Consts
from env import DogfightEnv, Config
from bots import Bots, N_STYLES
from train import Actor, make_actor

NAMES = ["passive", "turret", "strafer", "chaser", "peeker", "camper"]


def play(env, bots, me, foe, style, episodes, deterministic, max_steps=1400):
    """foe: an Actor or None (then scripted `style`). Returns a dict of averages for whoop 0."""
    B, dev = env.B, env.dev
    env.reset(torch.ones(B, dtype=torch.bool, device=dev))
    a1 = env.ar[1::2]
    bots.reset(a1, torch.full((B,), style, device=dev))
    obs, _ = env.observe()
    acc = {k: 0.0 for k in ("n", "win", "loss", "clock", "dealt", "taken", "shots", "hits", "bumps", "len")}
    fly = {k: 0.0 for k in ("aim", "fire", "los", "speed", "alt", "below", "range", "floor", "still", "steps")}
    for _ in range(max_steps):
        with torch.no_grad():
            act, _, _ = me.sample(obs, deterministic)
            if foe is None:
                act[1::2] = bots.act()[1::2]
            else:
                af, _, _ = foe.sample(obs[1::2])
                act[1::2] = af
            _, done, info = env.step(act)
        p = env.s["p"]
        fly["aim"] += env.aim[0::2].float().mean().item()
        fly["fire"] += env.fire[0::2].float().mean().item()
        fly["los"] += env.los[0::2].float().mean().item()
        fly["speed"] += env.s["v"][0::2].norm(dim=-1).mean().item()
        fly["alt"] += p[0::2, 1].mean().item()
        fly["below"] += (p[0::2, 1] < p[1::2, 1] - 0.5).float().mean().item()
        fly["range"] += (p[0::2] - p[1::2]).norm(dim=-1).mean().item()
        fly["floor"] += (p[0::2, 1] < 0.3).float().mean().item()
        fly["still"] += (env.s["v"][0::2].norm(dim=-1) < 0.3).float().mean().item()
        fly["steps"] += 1
        if done.any():
            idx = done.nonzero().squeeze(-1)
            w = info["win"].view(-1, 2)[idx, 0]
            to = info["timeout"][idx]
            acc["n"] += idx.numel()
            acc["win"] += (w > 0).sum().item()
            acc["loss"] += (w < 0).sum().item()
            acc["clock"] += to.sum().item()
            for k, t in (("dealt", env.ep_dealt), ("shots", env.ep_shots), ("hits", env.ep_hits), ("bumps", env.ep_bumps)):
                acc[k] += t[idx * 2].sum().item()
            acc["taken"] += env.ep_dealt[idx * 2 + 1].sum().item()
            acc["len"] += env.ep_len[idx].sum().item()
            env.reset(done)
            bots.reset(idx * 2 + 1, torch.full((idx.numel(),), style, device=dev))
        obs, _ = env.observe()
        if acc["n"] >= episodes:
            break
    n = max(acc["n"], 1)
    out = {"episodes": acc["n"], "win": acc["win"] / n, "loss": acc["loss"] / n, "clock": acc["clock"] / n, "dealt": acc["dealt"] / n, "taken": acc["taken"] / n,
           "accuracy": acc["hits"] / max(acc["shots"], 1), "bumps": acc["bumps"] / n, "seconds": acc["len"] / n * 0.05}
    for k in ("aim", "fire", "los", "speed", "alt", "below", "range", "floor", "still"):
        out[k] = fly[k] / max(fly["steps"], 1)
    return out


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("ckpt")
    ap.add_argument("--episodes", type=int, default=2000)
    ap.add_argument("--banks", default="gym:2048", help="where: gym:2048, mansion:2048, neon:2048, proc:64:32 (as train.py)")
    ap.add_argument("--rules", default="", help="fight everything under this venue's rule row (default: each venue's own; random in procedural arenas)")
    ap.add_argument("--versus", default="", help="also against this other checkpoint's main pilot")
    ap.add_argument("--deterministic", action="store_true")
    ap.add_argument("--out", default="")
    ap.add_argument("--every", type=int, default=1, help="evaluate against every k-th league snapshot")
    a = ap.parse_args()
    dev = "cuda"
    d = torch.load(a.ckpt, map_location=dev, weights_only=False)
    me = make_actor(d["L"][0]["actor"] if "L" in d else d["actor"], dev)
    c = Consts()
    from train import parse_banks
    from consts import venue_json
    from env import rules_row
    env = DogfightEnv(c, Config(banks=parse_banks(a.banks), shape=0.0, near_spawn=0.0, random_spawn=0.3, home_rules=1.0,
                                fixed_rules=rules_row(Consts(venue_json(a.rules))) if a.rules else None), dev)
    bots = Bots(env)
    res = {}
    fmt = "%-14s win %.2f  loss %.2f  clock %.2f  dealt %5.1f  taken %5.1f  acc %.2f  bumps %.1f  %4.1fs | aim %.2f los %.2f speed %.1f alt %.1f below %.2f range %.1f floor %.2f still %.2f"
    for s in range(N_STYLES):
        r = play(env, bots, me, None, s, a.episodes, a.deterministic)
        res[NAMES[s]] = r
        print(fmt % (NAMES[s], r["win"], r["loss"], r["clock"], r["dealt"], r["taken"], r["accuracy"], r["bumps"], r["seconds"], r["aim"], r["los"], r["speed"], r["alt"], r["below"], r["range"], r["floor"], r["still"]), flush=True)
    pool = d["pool"][::a.every]
    if a.versus:
        dv = torch.load(a.versus, map_location=dev, weights_only=False)
        pool = [{"state": dv["L"][0]["actor"], "tag": "versus", "id": 0, "iter": dv.get("it", 0)}] + pool
    for e in pool:
        foe = make_actor(e["state"], dev)
        r = play(env, bots, me, foe, 0, a.episodes, a.deterministic)
        nm = "%s%d@it%d" % (e.get("tag", "snap")[:9], e["id"], e["iter"])
        res[nm] = r
        print(fmt % (nm, r["win"], r["loss"], r["clock"], r["dealt"], r["taken"], r["accuracy"], r["bumps"], r["seconds"], r["aim"], r["los"], r["speed"], r["alt"], r["below"], r["range"], r["floor"], r["still"]), flush=True)
    if a.out:
        json.dump(res, open(a.out, "w"), indent=1)


if __name__ == "__main__":
    main()

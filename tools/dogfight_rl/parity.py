"""Observation and network parity between the game and the simulator.

godot/duel.gd (PARITY=file) dumps, for The Net's decisions in real matches: the raw
world state, the 72 numbers net_pilot.gd built from it, the network's input and output.
This rebuilds each observation with env.py from the raw state alone (its own geometry,
rays and line-of-sight test) and runs the same weights in PyTorch.
  python parity.py /scratch/parity.json weights.json [venue]      (136-input venue networks only)
"""
import json
import sys
import torch
from consts import Consts, venue_json
from env import DogfightEnv, Config, OBS_DELAYED

rows = json.load(open(sys.argv[1]))["rows"]
net = json.load(open(sys.argv[2]))
rows = [r for r in rows if r["raw"]["has_target"] and len(r["inp"]) == net["obs_dim"]]
B = len(rows)
dev = "cpu"
c = Consts(venue_json(sys.argv[3] if len(sys.argv) > 3 else "gym"))
env = DogfightEnv(c, Config(num_envs=B, obs_noise=0.0), dev)
t = lambda key, d=None: torch.tensor([r["raw"][key] for r in rows], dtype=torch.float32)
s = env.s


def put(a, val0, val1):
    a[0::2] = val0
    a[1::2] = val1


put(s["p"], t("p"), t("tp"))
put(s["v"], t("v"), t("tv"))
put(s["R"], torch.stack([t("bx"), t("by"), t("bz")], -1), torch.stack([t("tbx"), t("tby"), t("tbz")], -1))
put(s["w"], t("w"), torch.zeros(B, 3))
put(s["mt"], t("mt"), torch.zeros(B))
put(s["cam"], t("cam"), t("tcam"))
put(env.hp, t("hp"), t("thp"))
put(env.max_hp, t("max_hp"), t("tmax_hp"))
env.aim[0::2] = torch.tensor([bool(r["raw"]["aim"]) for r in rows])
env.cool[0::2] = t("cool")
env.bloom[0::2] = t("bloom")
env.recent[0::2] = t("recent")
env.time_left[:] = t("time_left")
env.arm[:] = t("arm")
env.sense()
los_g = torch.tensor([bool(r["raw"]["los"]) for r in rows])
los_s = env.los[0::2]
sector_sim = env.search_t[0::2] == 0.0
env.last_seen[0::2] = t("last_seen")
env.unseen_t[0::2] = t("unseen_t")
# The memory features are state the pilot carries; take the game's (dumped just after its two clocks advanced one decision).
env.last_seen_v[0::2] = t("last_seen_v")
env.hit_dir[0::2] = t("hit_dir")
env.hit_t[0::2] = t("hit_t") - 0.05
env.round_t[:] = t("round_t") - 0.05
env.search_t[0::2] = t("search_t")
env.heat[0::2] = t("heat")
env.overheated[0::2] = torch.tensor([bool(r["raw"]["overheated"]) for r in rows])
env.overheated[1::2] = torch.tensor([bool(r["raw"]["toverheated"]) for r in rows])
env.stun[0::2] = t("stun")
env.stun[1::2] = t("tstun")
env.zlat[0::2] = t("zlat")
env.aim[1::2] = torch.tensor([bool(r["raw"]["t_aim"]) for r in rows])
env.since_shot[1::2] = torch.tensor([0.0 if r["raw"]["t_fired"] else 9.0 for r in rows])
env.pk_live[:] = False
for i, r in enumerate(rows):
    for j, sp in enumerate(r["raw"]["pk"][:16]):
        assert max(abs(sp[k] - float(env.geo.spots[j, k])) for k in range(3)) < 1e-3, "pickup spots moved: re-export data/arena.json"
        env.pk_kind[i, j] = int(sp[3])
        env.pk_live[i, j] = bool(sp[4])
env.fx[0::2] = t("fx")
env.fx[1::2] = t("tfx")
env.shield[0::2] = t("shield")
env.shield[1::2] = t("tshield")
sector_game = t("search_t") == 0.0
print("search memory: sectors in view, game and simulator disagree on %d of %d" % ((sector_sim != sector_game).sum().item(), sector_game.numel()))
# Compare with the game's own line-of-sight answer in force (the disagreements are counted separately).
env.los[0::2] = los_g
o, _ = env.build_obs()
mine = o[0::2]
theirs = torch.tensor([r["obs"][:OBS_DELAYED] for r in rows])
err = (mine - theirs).abs()
print("decisions compared:", B)
print("line of sight: game and simulator disagree on %d of %d" % ((los_g != los_s).sum().item(), B))
names = [(0, 3, "velocity"), (3, 6, "up in body"), (6, 9, "angular velocity"), (9, 18, "height, hp, motor, gun state"), (18, 34, "opponent block"),
         (34, 60, "26 range rays"), (60, 66, "clock, position, heading"), (66, 76, "last-seen velocity, hit memory, flags"), (76, 94, "search memory, dice"), (94, 125, "pickups"), (125, 130, "heat, stuns"), (130, 142, "routes")]
for a, b, nm in names:
    e = err[:, a:b]
    print("  %-30s max abs err %.2e   mean %.2e" % (nm, e.max().item(), e.mean().item()))
ray = err[:, 34:60]
print("  rays off by more than 0.02 (20 cm): %d of %d" % ((ray > 0.02).sum().item(), ray.numel()))
print("observation: max abs err %.3e (excluding rays %.3e)" % (err.max().item(), torch.cat([err[:, :34], err[:, 60:]], 1).max().item()))
# The network itself: same input, both implementations.
W = [torch.tensor(L["w"]).view(L["n_out"], L["n_in"]) for L in net["layers"]]
Bv = [torch.tensor(L["b"]) for L in net["layers"]]
x = torch.tensor([r["inp"] for r in rows])
x = x[:, :W[0].shape[1]]
h = torch.tanh(x @ W[0].T + Bv[0])
h = torch.tanh(h @ W[1].T + Bv[1])
y = h @ W[2].T + Bv[2]
out = torch.tensor([r["out"][:6] for r in rows])
print("network output: max abs err %.3e over %d decisions" % ((y - out).abs().max().item(), B))

"""Observation and network parity between the game and the simulator (the general layout, 168 inputs).

godot/duel.gd (PARITY=file) dumps, for The Net's decisions in real matches: the raw world state, the
numbers net_pilot.gd built from it, the network's input and output. This rebuilds each observation with
env.py from the raw state alone (its own geometry, rays, line-of-sight test and route tables) and runs the
same weights in PyTorch.
  python parity.py /scratch/parity.json weights.json [venue]
(The older layouts, 72 / 96 / 116 / 148 inputs, are checked by this file as it was in the commits before.)
"""
import json
import sys
import torch
from consts import Consts, venue_json
from env import DogfightEnv, Config, OBS_DELAYED, rules_row

rows = json.load(open(sys.argv[1]))["rows"]
net = json.load(open(sys.argv[2]))
venue = sys.argv[3] if len(sys.argv) > 3 else "gym"
rows = [r for r in rows if r["raw"]["has_target"] and len(r["inp"]) == net["obs_dim"]]
B = len(rows)
dev = "cpu"
c = Consts()
env = DogfightEnv(c, Config(banks=[(venue, B)], obs_noise=0.0, fixed_rules=rules_row(Consts(venue_json(venue)))), dev)
t = lambda key, d=None: torch.tensor([r["raw"][key] for r in rows], dtype=torch.float32)
tb = lambda key: torch.tensor([bool(r["raw"][key]) for r in rows])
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
env.rof[:] = t("rof").repeat_interleave(2)
env.rules_obs = env._rules_obs(env.ar)
env.aim[0::2] = tb("aim")
env.cool[0::2] = t("cool")
env.bloom[0::2] = t("bloom")
env.recent[0::2] = t("recent")
env.time_left[:] = t("time_left")
env.arm[:] = t("arm")
env.sense()
los_g = tb("los")
los_s = env.los[0::2]
env.last_seen[0::2] = t("last_seen")
env.unseen_t[0::2] = t("unseen_t")
# The memory features are state the pilot carries; take the game's (dumped just after its two clocks advanced one decision).
env.last_seen_v[0::2] = t("last_seen_v")
env.hit_dir[0::2] = t("hit_dir")
env.hit_t[0::2] = t("hit_t") - 0.05
env.round_t[:] = t("round_t") - 0.05
env.heat[0::2] = t("heat")
env.overheated[0::2] = tb("overheated")
env.overheated[1::2] = tb("toverheated")
env.stun[0::2] = t("stun")
env.stun[1::2] = t("tstun")
env.zlat[0::2] = t("zlat")
env.aim[1::2] = tb("t_aim")
env.since_shot[1::2] = torch.tensor([0.0 if r["raw"]["t_fired"] else 9.0 for r in rows])
env.hear_n[0::2] = t("hear_n")
env.hear_on[0::2] = tb("hear_on")
env.pk_live[:] = False
for i, r in enumerate(rows):
    for j, sp in enumerate(r["raw"]["pk"][:16]):
        assert max(abs(sp[k] - float(env.geo.spots[i, j, k])) for k in range(3)) < 1e-3, "pickup spots moved: re-export data/arena*.json"
        env.pk_kind[i, j] = int(sp[3])
        env.pk_live[i, j] = bool(sp[4])
env.fx[0::2] = t("fx")
env.fx[1::2] = t("tfx")
env.shield[0::2] = t("shield")
env.shield[1::2] = t("tshield")
# Route hints: whether the game had one (its distance field may still be on its way) and to where; the route itself is the simulator's.
valid = torch.zeros(2 * B, 3, dtype=torch.bool)
goals = torch.zeros(2 * B, 3, 3)
valid[0::2] = torch.tensor([[bool(x) for x in r["raw"]["hint_valid"]] for r in rows])
goals[0::2] = torch.tensor([r["raw"]["hint_goal"] for r in rows])
env.hint_force = (valid, goals)
# Compare with the game's own line-of-sight answer in force (the disagreements are counted separately).
env.los[0::2] = los_g
o, _ = env.build_obs()
mine = o[0::2]
theirs = torch.tensor([r["obs"][:OBS_DELAYED] for r in rows])
err = (mine - theirs).abs()
print("decisions compared:", B, " venue:", venue)
print("line of sight: game and simulator disagree on %d of %d" % ((los_g != los_s).sum().item(), B))
names = [(0, 9, "velocity, attitude, spin"), (9, 20, "hp, motor, gun state, heat"), (20, 35, "opponent, firing solution"), (35, 55, "opponent's gun, memory, flags, dice"), (55, 60, "hearing"),
         (60, 102, "42 range rays"), (102, 133, "pickups"), (133, 138, "route hint: opponent"), (138, 148, "route hints: pickups"), (148, 162, "rules")]
for a, b, nm in names:
    e = err[:, a:b]
    print("  %-36s max abs err %.2e   mean %.2e" % (nm, e.max().item(), e.mean().item()))
ray = err[:, 60:102]
print("  rays off by more than 0.02: %d of %d" % ((ray > 0.02).sum().item(), ray.numel()))
hv = valid[0::2]
print("  route hints present: opponent %.0f%% of decisions out of sight, pickups %.0f%%; direction off by more than 0.05 in %d of %d hints" % (
    100.0 * hv[:, 0].float().sum().item() / max((~los_g).sum().item(), 1), 100.0 * hv[:, 1].float().mean().item(),
    sum(int(((err[:, 133 + 5 * q:136 + 5 * q].amax(-1) > 0.05) & hv[:, q]).sum()) for q in range(3)), int(hv.sum())))
print("observation: max abs err %.3e (excluding rays and hints %.3e)" % (err.max().item(), torch.cat([err[:, :60], err[:, 102:133], err[:, 148:]], 1).max().item()))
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

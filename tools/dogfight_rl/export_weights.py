"""Writes the actor of a checkpoint as the small JSON file features/dogfight/net_pilot.gd loads.
  python export_weights.py /scratch/run1/latest.pt ../../features/dogfight/nets/the_net.json [--sample] [--name "THE NET"]
"""
import argparse
import json
import torch


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("ckpt")
    ap.add_argument("out")
    ap.add_argument("--sample", action="store_true", help="sample the actions as in training instead of taking the mean")
    ap.add_argument("--name", default="THE NET")
    ap.add_argument("--temperature", type=float, default=1.0, help="with --sample: scale of the sampling noise")
    ap.add_argument("--learner", type=int, default=0, help="which learner of a league checkpoint (0: the main pilot)")
    ap.add_argument("--act_every", type=int, default=3)
    ap.add_argument("--obs_delay", type=int, default=2)
    a = ap.parse_args()
    d = torch.load(a.ckpt, map_location="cpu", weights_only=False)
    sd = d["L"][a.learner]["actor"] if "L" in d else (d["actor"] if "actor" in d else d)
    layers = []
    for nm in ("l1", "l2", "out"):
        w = sd[nm + ".weight"]
        layers.append({"n_in": w.shape[1], "n_out": w.shape[0], "w": [round(float(x), 6) for x in w.reshape(-1)], "b": [round(float(x), 6) for x in sd[nm + ".bias"]]})
    out = {"name": a.name, "obs_dim": layers[0]["n_in"], "act_every": a.act_every, "obs_delay": a.obs_delay, "sample": bool(a.sample), "temperature": a.temperature,
           "logstd": [round(float(x), 4) for x in sd["logstd"]], "iter": int(d.get("it", 0)) if isinstance(d, dict) else 0, "layers": layers}
    with open(a.out, "w") as f:
        json.dump(out, f, separators=(",", ":"))
    print("wrote", a.out, "params", sum(len(L["w"]) + len(L["b"]) for L in layers))


if __name__ == "__main__":
    main()

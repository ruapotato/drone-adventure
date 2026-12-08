"""PPO with league self-play for the dogfight simulator (env.py).

A compact PPO of our own (clipped surrogate, GAE, separate actor and critic;
the critic also sees the opponent's true state). Opponents per duel are drawn from:
  * scripted pilots (bots.py),
  * the current policy itself (both sides then learn),
  * frozen past versions (the league pool), sampled with a preference for the
    ones the learner still loses to.
Curriculum: 1 shoot a passive target that starts close and in sight ->
2 duel the scripted pilots -> 3 the league, with the early shaping annealed away.

  python train.py --out /scratch/run1 [--hours 3] [--envs 16384] [--resume ckpt.pt]
"""
import argparse
import json
import math
import os
import random
import time
import torch
import torch.nn as nn

from consts import Consts
from env import DogfightEnv, Config, OBS_DIM, OBS_DELAYED, PRIV_DIM, ACT_DIM
from bots import Bots, N_STYLES

HID = 128


class Actor(nn.Module):
    def __init__(self, hid=HID):
        super().__init__()
        self.l1 = nn.Linear(OBS_DIM, hid)
        self.l2 = nn.Linear(hid, hid)
        self.out = nn.Linear(hid, ACT_DIM)
        self.logstd = nn.Parameter(torch.full((4,), -0.7))
        nn.init.orthogonal_(self.l1.weight, math.sqrt(2))
        nn.init.orthogonal_(self.l2.weight, math.sqrt(2))
        nn.init.orthogonal_(self.out.weight, 0.01)
        nn.init.zeros_(self.out.bias)
        with torch.no_grad():
            self.out.bias[4] = -1.0       # aim button: mostly off to begin with
            self.out.bias[5] = -1.0       # trigger likewise

    def forward(self, obs):
        h = torch.tanh(self.l1(obs))
        h = torch.tanh(self.l2(h))
        return self.out(h)

    def sample(self, obs, deterministic=False):
        """Returns the action for the env (N,6: sticks then +-1 buttons), the raw sample and its log-prob."""
        o = self.forward(obs)
        mean, logits = o[:, :4], o[:, 4:]
        std = self.logstd.exp().clamp(0.05, 1.5)
        if deterministic:
            raw = mean
            btn = (logits > 0).float()
        else:
            raw = mean + torch.randn_like(mean) * std
            btn = (torch.rand_like(logits) < torch.sigmoid(logits)).float()
        logp = self.logp(o, raw, btn)
        return torch.cat([raw, btn * 2 - 1], -1), torch.cat([raw, btn], -1), logp

    def logp(self, o, raw, btn):
        mean, logits = o[:, :4], o[:, 4:]
        logstd = self.logstd.clamp(math.log(0.05), math.log(1.5))
        lp = (-0.5 * ((raw - mean) / logstd.exp()) ** 2 - logstd - 0.5 * math.log(2 * math.pi)).sum(-1)
        lb = -(nn.functional.binary_cross_entropy_with_logits(logits, btn, reduction="none")).sum(-1)
        return lp + lb

    def entropy(self, o):
        logits = o[:, 4:]
        pr = torch.sigmoid(logits)
        hb = -(pr * torch.log(pr + 1e-8) + (1 - pr) * torch.log(1 - pr + 1e-8)).sum(-1)
        return (self.logstd + 0.5 * math.log(2 * math.pi * math.e)).sum() + hb


class Critic(nn.Module):
    def __init__(self, hid=256):
        super().__init__()
        self.net = nn.Sequential(nn.Linear(OBS_DELAYED + PRIV_DIM + ACT_DIM, hid), nn.Tanh(), nn.Linear(hid, hid), nn.Tanh(), nn.Linear(hid, 1))

    def forward(self, x):
        return self.net(x).squeeze(-1)


# Opponent kinds per duel.
K_SELF = 0
K_BOT = 1            # 1..N_STYLES: scripted style k-1
K_SNAP = 10          # 10 + slot

STAGES = {
    1: {"bots": [1.0, 0, 0, 0, 0, 0], "self": 0.0, "snap": 0.0, "near": 0.8, "random": 0.2},
    2: {"bots": [0.08, 0.2, 0.2, 0.12, 0.25, 0.15], "self": 0.0, "snap": 0.0, "near": 0.2, "random": 0.4},
    3: {"bots": [0.07, 0.04, 0.04, 0.03, 0.10, 0.10], "self": 0.25, "snap": 0.37, "near": 0.05, "random": 0.45},
}


class Trainer:
    def __init__(self, args):
        self.args = args
        self.dev = "cuda"
        self.c = Consts()
        self.cfg = Config(num_envs=args.envs, obs_delay=args.obs_delay, act_every=args.act_every, jerk_cost=args.jerk_cost,
                          clock_reward=args.clock_reward, ground_cost=args.ground_cost, clock_penalty=args.clock_penalty, slide_knock=args.slide_knock)
        self.env = DogfightEnv(self.c, self.cfg, self.dev)
        self.bots = Bots(self.env)
        self.actor = Actor().to(self.dev)
        self.critic = Critic().to(self.dev)
        self.opt = torch.optim.Adam(list(self.actor.parameters()) + list(self.critic.parameters()), lr=args.lr, eps=1e-5)
        B = self.env.B
        self.kind = torch.zeros(B, dtype=torch.long, device=self.dev)
        self.slots = [Actor().to(self.dev) for _ in range(args.slots)]
        self.slot_id = [-1] * args.slots          # which pool entry each slot holds
        self.pool = []                            # [{"id", "iter", "state", "wr"}]
        self.newest_id = -1
        self.next_snap_id = 0
        self.stage = 1
        self.stage_iter = 0
        self.it = 0
        self.samples = 0
        self.since_snap = 0
        self.ema = {"dealt": 0.0, "bot_wr": 0.0, "latest_wr": 0.5}
        self.kind_stats = {}
        self.t_start = time.time()
        self.train_secs = 0.0
        os.makedirs(args.out, exist_ok=True)
        if args.resume:
            self.load(args.resume)
        for path in [x for x in args.extra_pool.split(",") if x]:
            # Permanent league members from other runs (same observation layout): styles this run would not meet otherwise.
            d = torch.load(path, map_location=self.dev, weights_only=False)
            self.pool.append({"id": self.next_snap_id, "iter": -1, "state": d["actor"] if "actor" in d else d, "wr": 0.5, "fixed": True})
            self.next_snap_id += 1
        if args.stage:
            self.stage = args.stage
        self._apply_stage()
        self.assign(torch.ones(B, dtype=torch.bool, device=self.dev))
        self.obs = self.env.observe()

    # -----------------------------------------------------------------------------
    def _apply_stage(self):
        st = STAGES[self.stage]
        self.cfg.near_spawn = st["near"]
        self.cfg.random_spawn = st["random"]
        self.cfg.hidden_spawn = self.args.hidden_spawn if self.stage == 3 else 0.0
        if self.stage < 3:
            self.cfg.shape = 1.0
        else:
            self.cfg.shape = max(0.0, 1.0 - self.stage_iter / float(self.args.anneal))
        probs = list(st["bots"]) + [st["self"], st["snap"] if self.pool else 0.0]
        if st["snap"] > 0 and not self.pool:
            probs[N_STYLES] += st["snap"]
        self.kind_probs = torch.tensor(probs, device=self.dev)

    def assign(self, mask):
        """Draw the opponent kind for the duels that are starting."""
        idx = mask.nonzero().squeeze(-1)
        k = idx.numel()
        if k == 0:
            return
        pick = torch.multinomial(self.kind_probs, k, replacement=True)
        kind = torch.where(pick < N_STYLES, pick + K_BOT, torch.where(pick == N_STYLES, torch.zeros_like(pick), K_SNAP + torch.randint(0, self.args.slots, (k,), device=self.dev)))
        self.kind[idx] = kind
        style = (kind - K_BOT).clamp(0, N_STYLES - 1)
        self.bots.reset(idx * 2 + 1, style)

    def refresh_slots(self):
        """Load league members into the opponent slots: half uniformly, half the ones we lose to."""
        if not self.pool:
            return
        for j in range(self.args.slots):
            own = [p for p in self.pool if not p.get("fixed")]
            if j == 0 and own:
                e = own[-1]                                     # the newest is always present
            elif j % 2 == 0:
                e = random.choice(self.pool)
            else:
                w = [(1.0 - p["wr"]) ** 2 + 0.02 for p in self.pool]
                e = random.choices(self.pool, weights=w)[0]
            self.slots[j].load_state_dict(e["state"])
            self.slot_id[j] = e["id"]

    def add_snapshot(self):
        state = {k: v.clone() for k, v in self.actor.state_dict().items()}
        self.pool.append({"id": self.next_snap_id, "iter": self.it, "state": state, "wr": 0.5})
        self.newest_id = self.next_snap_id
        self.next_snap_id += 1
        self.since_snap = 0
        self.ema["latest_wr"] = 0.5
        if len(self.pool) > self.args.pool:
            # Thin the older half, keeping the first few (the early styles) for variety.
            free = [j for j in range(2, len(self.pool) // 2 + 2) if not self.pool[j].get("fixed")]
            if free:
                self.pool.pop(random.choice(free))
        torch.save(state, os.path.join(self.args.out, "snap_%04d.pt" % self.pool[-1]["id"]))

    # -----------------------------------------------------------------------------
    def shaping(self, prev_dist):
        """Early help, annealed to nothing: keep the gun near the target while it is in sight,
        and close in while it is not."""
        env, c = self.env, self.c
        s = env.s
        if self.cfg.shape <= 0.0:
            return torch.zeros(env.N, device=self.dev), prev_dist
        import flight as F
        rel = s["p"][env.opp] - s["p"]
        dist = rel.norm(dim=-1).clamp(min=1e-6)
        gd = F.gun_dir(c, s)
        ang = torch.acos(((gd * rel).sum(-1) / dist).clamp(-1, 1))
        r = 0.004 * torch.exp(-(ang / 0.25) ** 2) * env.los.float()
        r = r + 0.01 * (prev_dist - dist).clamp(-1.0, 1.0) * (~env.los).float()
        return r * self.cfg.shape, dist

    def rollout(self):
        env, args = self.env, self.args
        T, N, B = args.horizon, env.N, env.B
        dev = self.dev
        buf = {"obs": torch.zeros(T, N, OBS_DIM, device=dev), "cobs": torch.zeros(T, N, OBS_DELAYED + PRIV_DIM + ACT_DIM, device=dev),
               "act": torch.zeros(T, N, ACT_DIM, device=dev), "logp": torch.zeros(T, N, device=dev), "val": torch.zeros(T + 1, N, device=dev),
               "rew": torch.zeros(T, N, device=dev), "done": torch.zeros(T, N, device=dev), "mask": torch.zeros(T, N, device=dev)}
        ep = {"n": torch.zeros(20, device=dev), "win": torch.zeros(20, device=dev), "loss": torch.zeros(20, device=dev), "dealt": torch.zeros(20, device=dev),
              "taken": torch.zeros(20, device=dev), "shots": torch.zeros(20, device=dev), "hits": torch.zeros(20, device=dev), "bumps": torch.zeros(20, device=dev), "ground": torch.zeros(20, device=dev),
              "len": torch.zeros(20, device=dev), "timeout": torch.zeros(20, device=dev)}
        aim_frac = 0.0
        fire_frac = 0.0
        rel = env.s["p"][env.opp] - env.s["p"]
        prev_dist = rel.norm(dim=-1)
        is_a1 = (env.ar % 2 == 1)
        for t in range(T):
            obs, cobs = self.obs
            with torch.no_grad():
                act, raw, logp = self.actor.sample(obs)
                cin = torch.cat([cobs, env.last_act], -1)
                val = self.critic(cin)
                kind_n = self.kind.repeat_interleave(2)
                learner = ~is_a1 | (kind_n == K_SELF)
                bot_m = is_a1 & (kind_n >= K_BOT) & (kind_n < K_SNAP)
                if bot_m.any():
                    bact = self.bots.act()
                    act = torch.where(bot_m.unsqueeze(-1), bact, act)
                for j in range(args.slots):
                    m = is_a1 & (kind_n == K_SNAP + j)
                    if m.any():
                        ii = m.nonzero().squeeze(-1)
                        a_j, _, _ = self.slots[j].sample(obs[ii])
                        act[ii] = a_j
                hits_before = env.ep_hits.clone()
                rew, done, info = env.step(act)
                rew = rew + args.hit_bonus * (env.ep_hits - hits_before)
                sh, prev_dist = self.shaping(prev_dist)
                # Trigger discipline. Every round fired costs a little (so a miss is a loss and a hit, worth 0.15,
                # still pays: break-even accuracy = shot cost / 0.15), rising over the run; having the enemy in
                # view and not shooting costs too; and every decision of an undecided round costs a trickle.
                shot_cost = args.shot_cost + (args.shot_cost_end - args.shot_cost) * min(1.0, self.it / float(max(args.shot_ramp, 1))) if args.shot_cost_end > 0 else args.shot_cost
                fired = (env.since_shot < self.cfg.act_every * self.c.dt - 1e-6).float()
                rew = rew + sh - shot_cost * fired - args.blind_cost * fired * (~env.los).float() - args.idle_cost * (env.los & ~env.fire).float() - args.time_cost
            buf["obs"][t] = obs
            buf["cobs"][t] = cin
            buf["act"][t] = raw
            buf["logp"][t] = logp
            buf["val"][t] = val
            buf["rew"][t] = rew
            buf["done"][t] = done.repeat_interleave(2).float()
            buf["mask"][t] = learner.float()
            aim_frac += (env.aim & learner).float().sum().item() / learner.float().sum().item()
            fire_frac += (env.fire & learner).float().sum().item() / learner.float().sum().item()
            if done.any():
                idx = done.nonzero().squeeze(-1)
                kd = self.kind[idx]
                w = info["win"].view(-1, 2)[idx, 0]
                to = info["timeout"][idx]
                ld = info["lead"].view(-1, 2)[idx, 0]
                res = torch.where(to, 0.5 + 0.25 * ld, 0.5 + 0.5 * w)       # 1 win .. 0 loss (a clock win counts 0.75)
                kk = torch.where(kd >= K_SNAP, torch.full_like(kd, 10), kd)
                a0 = idx * 2
                for name, v in (("n", torch.ones_like(res)), ("win", (res > 0.6).float()), ("loss", (res < 0.4).float()), ("dealt", env.ep_dealt[a0]), ("taken", env.ep_dealt[a0 + 1]),
                                ("shots", env.ep_shots[a0]), ("hits", env.ep_hits[a0]), ("bumps", env.ep_bumps[a0]), ("ground", env.ep_ground[a0]), ("len", env.ep_len[idx]), ("timeout", to.float())):
                    ep[name].index_add_(0, kk, v)
                # League book-keeping: results against each pool member.
                for j in range(args.slots):
                    m = kd == K_SNAP + j
                    if m.any() and self.slot_id[j] >= 0:
                        r_mean = res[m].mean().item()
                        for e in self.pool:
                            if e["id"] == self.slot_id[j]:
                                e["wr"] = 0.9 * e["wr"] + 0.1 * r_mean
                                if e is self.pool[-1] or e["id"] == self.newest_id:
                                    self.ema["latest_wr"] = 0.8 * self.ema["latest_wr"] + 0.2 * r_mean
                env.reset(done)
                self.assign(done)
                both = torch.stack([idx * 2, idx * 2 + 1], -1).reshape(-1)
                rel = env.s["p"][env.opp] - env.s["p"]
                prev_dist[both] = rel.norm(dim=-1)[both]
            self.obs = env.observe()
        with torch.no_grad():
            obs, cobs = self.obs
            buf["val"][T] = self.critic(torch.cat([cobs, env.last_act], -1))
        stats = {k: v.tolist() for k, v in ep.items()}
        stats["aim_frac"] = aim_frac / T
        stats["fire_frac"] = fire_frac / T
        return buf, stats

    def update(self, buf):
        args = self.args
        T, N = buf["rew"].shape
        with torch.no_grad():
            adv = torch.zeros(T, N, device=self.dev)
            last = torch.zeros(N, device=self.dev)
            for t in reversed(range(T)):
                nd = 1.0 - buf["done"][t]
                delta = buf["rew"][t] + args.gamma * buf["val"][t + 1] * nd - buf["val"][t]
                last = delta + args.gamma * args.lam * nd * last
                adv[t] = last
            ret = adv + buf["val"][:T]
        keep = buf["mask"].reshape(-1) > 0.5
        f = lambda x: x.reshape(T * N, *x.shape[2:])[keep]
        obs, cobs, act, logp_old, adv, ret = f(buf["obs"]), f(buf["cobs"]), f(buf["act"]), f(buf["logp"]), f(adv), f(ret)
        # For the smoothness term: the observation one step later in the same episode (or itself).
        nxt = torch.cat([buf["obs"][1:], buf["obs"][-1:]], 0)
        same = torch.cat([1.0 - buf["done"][:-1], torch.zeros(1, N, device=self.dev)], 0)
        nobs, same = f(nxt), f(same)
        adv = (adv - adv.mean()) / (adv.std() + 1e-8)
        M = obs.shape[0]
        mb = M // args.minibatches
        info = {"kl": 0.0, "vloss": 0.0, "ent": 0.0, "clip": 0.0, "smooth": 0.0}
        n_up = 0
        stop = False
        for epoch in range(args.epochs):
            perm = torch.randperm(M, device=self.dev)
            for i in range(args.minibatches):
                ii = perm[i * mb:(i + 1) * mb]
                o = self.actor(obs[ii])
                lp = self.actor.logp(o, act[ii, :4], act[ii, 4:])
                ratio = torch.exp(lp - logp_old[ii])
                a = adv[ii]
                pl = -torch.min(ratio * a, ratio.clamp(1 - args.clip, 1 + args.clip) * a).mean()
                ent = self.actor.entropy(o).mean()
                v = self.critic(cobs[ii])
                vl = 0.5 * ((v - ret[ii]) ** 2).mean()
                # Smooth hands (after CAPS, Mysore et al. 2021): the mean action should not jump between
                # consecutive observations. A property of the policy, so exploration noise is not punished.
                o2 = self.actor(nobs[ii])
                d1 = ((o[:, :4].clamp(-1, 1) - o2[:, :4].clamp(-1, 1)) ** 2).sum(-1)
                d2 = ((torch.sigmoid(o[:, 4:]) - torch.sigmoid(o2[:, 4:])) ** 2).sum(-1)
                smooth = ((d1 + 0.5 * d2) * same[ii]).mean()
                loss = pl + args.vf * vl - args.ent * ent + args.smooth * smooth
                self.opt.zero_grad(set_to_none=True)
                loss.backward()
                nn.utils.clip_grad_norm_(list(self.actor.parameters()) + list(self.critic.parameters()), 1.0)
                self.opt.step()
                with torch.no_grad():
                    kl = (logp_old[ii] - lp).mean().item()
                info["kl"] += kl
                info["vloss"] += vl.item()
                info["ent"] += ent.item()
                info["smooth"] += smooth.item()
                info["clip"] += ((ratio - 1).abs() > args.clip).float().mean().item()
                n_up += 1
                if kl > args.kl_stop:
                    stop = True
                    break
            if stop:
                break
        for k in info:
            info[k] /= max(n_up, 1)
        info["samples"] = M
        info["ret"] = ret.mean().item()
        info["rew"] = (buf["rew"] * buf["mask"]).sum().item() / buf["mask"].sum().item()
        return info

    # -----------------------------------------------------------------------------
    def curriculum(self, stats):
        n = stats["n"]
        e = self.ema
        tot = sum(n)
        if tot > 0:
            dealt = sum(stats["dealt"]) / tot / 100.0
            e["dealt"] = 0.9 * e["dealt"] + 0.1 * dealt
        nb = sum(n[K_BOT + 1:K_BOT + N_STYLES])
        if nb > 0:
            wr = sum(stats["win"][K_BOT + 1:K_BOT + N_STYLES]) / nb
            e["bot_wr"] = 0.9 * e["bot_wr"] + 0.1 * wr
        self.stage_iter += 1
        self.since_snap += 1
        if self.stage == 1 and e["dealt"] > 0.6 and self.stage_iter > 20:
            self.stage, self.stage_iter = 2, 0
        elif self.stage == 2 and e["bot_wr"] > 0.65 and self.stage_iter > 30:
            self.stage, self.stage_iter = 3, 0
            self.add_snapshot()
        elif self.stage == 3:
            if (e["latest_wr"] > 0.6 and self.since_snap >= self.args.snap_min) or self.since_snap >= self.args.snap_max:
                self.add_snapshot()
        self._apply_stage()
        if self.stage == 3 and self.it % 5 == 0:
            self.refresh_slots()

    def save(self, name="latest.pt"):
        torch.save({"actor": self.actor.state_dict(), "critic": self.critic.state_dict(), "opt": self.opt.state_dict(), "pool": self.pool,
                    "next_snap_id": self.next_snap_id, "stage": self.stage, "stage_iter": self.stage_iter, "it": self.it, "samples": self.samples,
                    "ema": self.ema, "since_snap": self.since_snap, "train_secs": self.train_secs}, os.path.join(self.args.out, name))

    def load(self, path):
        d = torch.load(path, map_location=self.dev, weights_only=False)
        self.actor.load_state_dict(d["actor"])
        self.critic.load_state_dict(d["critic"])
        self.opt.load_state_dict(d["opt"])
        for g in self.opt.param_groups:
            g["lr"] = self.args.lr
        self.pool = d["pool"]
        self.next_snap_id = d["next_snap_id"]
        self.stage, self.stage_iter, self.it, self.samples = d["stage"], d["stage_iter"], d["it"], d["samples"]
        self.ema, self.since_snap = d["ema"], d["since_snap"]
        self.train_secs = d.get("train_secs", 0.0)
        self.refresh_slots()

    def run(self):
        args = self.args
        log = open(os.path.join(args.out, "log.jsonl"), "a")
        names = ["self"] + ["bot%d" % i for i in range(N_STYLES)] + [""] * (9 - N_STYLES) + ["league"]
        t_run = time.time()
        while True:
            t0 = time.time()
            buf, stats = self.rollout()
            t1 = time.time()
            info = self.update(buf)
            self.it += 1
            self.samples += info["samples"]
            self.curriculum(stats)
            dt = time.time() - t0
            self.train_secs += dt
            row = {"it": self.it, "stage": self.stage, "samples": self.samples, "hours": self.train_secs / 3600.0, "shape": self.cfg.shape,
                   "pool": len(self.pool), "ema": dict(self.ema), "logstd": self.actor.logstd.tolist(), "t_roll": t1 - t0, "t_upd": time.time() - t1}
            row.update(info)
            row["aim_frac"], row["fire_frac"] = stats["aim_frac"], stats["fire_frac"]
            per = {}
            for k, nm in enumerate(names):
                n = stats["n"][k]
                if nm and n > 0:
                    per[nm] = {"n": n, "win": stats["win"][k] / n, "loss": stats["loss"][k] / n, "dealt": stats["dealt"][k] / n, "taken": stats["taken"][k] / n,
                               "acc": stats["hits"][k] / max(stats["shots"][k], 1.0), "shots": stats["shots"][k] / n, "bumps": stats["bumps"][k] / n, "ground": stats["ground"][k] / max(stats["len"][k], 1.0),
                               "len": stats["len"][k] / n, "timeout": stats["timeout"][k] / n}
            row["per"] = per
            log.write(json.dumps(row) + "\n")
            log.flush()
            if self.it % 10 == 0 or self.it < 5:
                s = " ".join("%s %.2f/%.0f" % (nm, p["win"], p["dealt"]) for nm, p in per.items())
                print("it %d st %d %.2fh samp %.0fM rew %.4f kl %.4f ent %.2f sm %.3f aim %.2f fire %.2f pool %d latest %.2f | %s" % (
                    self.it, self.stage, self.train_secs / 3600.0, self.samples / 1e6, info["rew"], info["kl"], info["ent"], info["smooth"], stats["aim_frac"], stats["fire_frac"],
                    len(self.pool), self.ema["latest_wr"], s), flush=True)
            if self.it % 25 == 0:
                self.save()
            if self.it % 500 == 0:
                self.save("ckpt_%06d.pt" % self.it)
            if (time.time() - t_run) / 3600.0 > args.hours or (args.iters and self.it >= args.iters):
                break
        self.save()
        print("done: it %d, %.2f h" % (self.it, self.train_secs / 3600.0))


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", required=True)
    ap.add_argument("--resume", default="")
    ap.add_argument("--hours", type=float, default=3.0)
    ap.add_argument("--iters", type=int, default=0)
    ap.add_argument("--stage", type=int, default=0)
    ap.add_argument("--envs", type=int, default=16384)
    ap.add_argument("--horizon", type=int, default=32)
    ap.add_argument("--epochs", type=int, default=3)
    ap.add_argument("--minibatches", type=int, default=4)
    ap.add_argument("--lr", type=float, default=3e-4)
    ap.add_argument("--gamma", type=float, default=0.996)
    ap.add_argument("--lam", type=float, default=0.95)
    ap.add_argument("--clip", type=float, default=0.2)
    ap.add_argument("--vf", type=float, default=1.0)
    ap.add_argument("--ent", type=float, default=0.003)
    ap.add_argument("--kl_stop", type=float, default=0.03)
    ap.add_argument("--anneal", type=int, default=400)
    ap.add_argument("--slots", type=int, default=6)
    ap.add_argument("--pool", type=int, default=40)
    ap.add_argument("--snap_min", type=int, default=40)
    ap.add_argument("--snap_max", type=int, default=150)
    ap.add_argument("--obs_delay", type=int, default=2)
    ap.add_argument("--act_every", type=int, default=3)
    ap.add_argument("--jerk_cost", type=float, default=0.0005)
    ap.add_argument("--smooth", type=float, default=0.05)
    ap.add_argument("--shot_cost", type=float, default=0.001)
    ap.add_argument("--clock_reward", type=float, default=0.5)
    ap.add_argument("--clock_penalty", type=float, default=0.0)
    ap.add_argument("--hidden_spawn", type=float, default=0.0, help="stage 3: share of rounds that start out of sight with a stale last sighting")
    ap.add_argument("--hit_bonus", type=float, default=0.0, help="extra reward per round that lands, on top of the damage it does (0.15)")
    ap.add_argument("--shot_cost_end", type=float, default=0.0, help="ramp the per-round cost to this by --shot_ramp iterations (0: constant)")
    ap.add_argument("--shot_ramp", type=int, default=1000)
    ap.add_argument("--blind_cost", type=float, default=0.0, help="extra cost per round fired with the enemy out of sight")
    ap.add_argument("--idle_cost", type=float, default=0.0, help="per decision with the enemy in sight and the trigger not pulled")
    ap.add_argument("--time_cost", type=float, default=0.0, help="per decision of an undecided round")
    ap.add_argument("--slide_knock", type=float, default=0.0)
    ap.add_argument("--extra_pool", default="")
    ap.add_argument("--ground_cost", type=float, default=0.0)
    args = ap.parse_args()
    torch.backends.cuda.matmul.allow_tf32 = True
    Trainer(args).run()


if __name__ == "__main__":
    main()

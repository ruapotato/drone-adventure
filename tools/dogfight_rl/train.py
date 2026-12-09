"""PPO with a self-play league for the dogfight simulator (env.py).

A compact PPO of our own (clipped surrogate, GAE, separate actor and critic; the
critic also sees the opponent's true state). One process trains:
  * the MAIN pilot, against itself, frozen past versions of itself, past exploiters,
    permanent members from earlier experiments (the floor camper, the wall rusher),
    scripted pilots (bots.py) and the live exploiters;
  * EXPLOITERS (--exploiters n): each plays only the current main pilot and is paid
    only for beating it. Every --expl_period iterations an exploiter is frozen into
    the main pilot's league and restarted from the main pilot's weights, so whatever
    fixed habit the main pilot has, something that learned to punish it stays in the
    league for good.
Curriculum for the main pilot: 1 shoot a passive target that starts close and in
sight -> 2 duel the scripted pilots -> 3 the league, early shaping annealed away.

  python train.py --out /scratch/run [--hours 5] [--resume /scratch/run/latest.pt]
  python train.py --out /scratch/expl --versus final.pt --hours 0.5     (exploitability check:
      a fresh pilot goes through stages 1 and 2 and then plays only the frozen final)
One trainer per --out directory.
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

HID = 160


class Actor(nn.Module):
    def __init__(self, hid=HID, n_in=OBS_DIM):
        super().__init__()
        self.n_in = n_in
        self.l1 = nn.Linear(n_in, hid)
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
        if self.n_in != obs.shape[1]:
            # An earlier network: it reads a prefix of today's observation plus the last action.
            obs = torch.cat([obs[:, :self.n_in - ACT_DIM], obs[:, -ACT_DIM:]], -1)
        h = torch.tanh(self.l1(obs))
        h = torch.tanh(self.l2(h))
        return self.out(h)

    def sample(self, obs, deterministic=False, temperature=1.0):
        """Returns the action for the env (N,6: sticks then +-1 buttons), the raw sample and its log-prob."""
        o = self.forward(obs)
        mean, logits = o[:, :4], o[:, 4:]
        std = self.logstd.exp().clamp(0.05, 1.5)
        if deterministic:
            raw = mean
            btn = (logits > 0).float()
        else:
            raw = mean + torch.randn_like(mean) * std * temperature
            btn = (torch.rand_like(logits) < torch.sigmoid(logits / max(temperature, 1e-3))).float()
        logp = self.logp(o, raw, btn)
        return torch.cat([raw, btn * 2 - 1], -1), torch.cat([raw, btn], -1), logp

    def logp(self, o, raw, btn):
        mean, logits = o[:, :4], o[:, 4:]
        logstd = self.logstd.clamp(math.log(0.05), math.log(1.5))
        lp = (-0.5 * ((raw - mean) / logstd.exp()) ** 2 - logstd - 0.5 * math.log(2 * math.pi)).sum(-1)
        lb = -(nn.functional.binary_cross_entropy_with_logits(logits, btn, reduction="none")).sum(-1)
        return lp + lb

    def entropy(self, o):
        pr = torch.sigmoid(o[:, 4:])
        hb = -(pr * torch.log(pr + 1e-8) + (1 - pr) * torch.log(1 - pr + 1e-8)).sum(-1)
        return (self.logstd + 0.5 * math.log(2 * math.pi * math.e)).sum() + hb


def make_actor(state, dev="cuda"):
    """An Actor of whatever size the state dict is (this experiment's or the first one's)."""
    w = state["l1.weight"]
    a = Actor(hid=w.shape[0], n_in=w.shape[1]).to(dev)
    a.load_state_dict(state)
    with torch.no_grad():
        a.logstd.clamp_(math.log(0.05), 0.0)
    return a


class Critic(nn.Module):
    def __init__(self, hid=256):
        super().__init__()
        self.net = nn.Sequential(nn.Linear(OBS_DELAYED + PRIV_DIM + ACT_DIM, hid), nn.Tanh(), nn.Linear(hid, hid), nn.Tanh(), nn.Linear(hid, 1))

    def forward(self, x):
        return self.net(x).squeeze(-1)


class Learner:
    def __init__(self, args, dev, ent):
        self.actor = Actor(hid=args.hid).to(dev)
        self.critic = Critic().to(dev)
        self.ent = ent
        self.args = args
        self.new_opt()

    def new_opt(self):
        self.opt = torch.optim.Adam(list(self.actor.parameters()) + list(self.critic.parameters()), lr=self.args.lr, eps=1e-5)

    def state(self):
        return {"actor": self.actor.state_dict(), "critic": self.critic.state_dict(), "opt": self.opt.state_dict()}

    def load(self, d):
        a, cr = dict(d["actor"]), dict(d["critic"])
        grown = a["l1.weight"].shape[1] != OBS_DIM
        if grown:
            # The observation has grown since this checkpoint: new inputs start with zero weights,
            # so the pilot flies exactly as it did until it learns to use them.
            def widen(w, n_old_front, n_new):
                return torch.cat([w[:, :n_old_front], torch.zeros(w.shape[0], n_new - w.shape[1], device=w.device), w[:, n_old_front:]], 1)
            n_old = a["l1.weight"].shape[1] - ACT_DIM
            a["l1.weight"] = widen(a["l1.weight"], n_old, OBS_DIM)
            cr["net.0.weight"] = widen(cr["net.0.weight"], n_old, OBS_DELAYED + PRIV_DIM + ACT_DIM)
        a["logstd"] = a["logstd"].clamp(math.log(0.05), -0.5)
        self.actor.load_state_dict(a)
        self.critic.load_state_dict(cr)
        if not grown:
            self.opt.load_state_dict(d["opt"])


# Opponent kinds per duel (who flies whoop 1). In an exploiter's duels whoop 1 is always the main pilot.
K_SELF = 0
K_BOT = 1            # 1..N_STYLES: scripted style k-1
K_SNAP = 10          # 10 + slot: a league member
K_EXPL = 30          # 30 + j: live exploiter j
K_LEG = 60           # the gym's Original (the_net.json), frozen, through its own observation layout (gym duels only)

STAGES = {
    1: {"bots": [1.0, 0, 0, 0, 0, 0], "self": 0.0, "snap": 0.0, "near": 0.8, "random": 0.2},
    2: {"bots": [0.08, 0.2, 0.2, 0.12, 0.25, 0.15], "self": 0.0, "snap": 0.0, "near": 0.2, "random": 0.4},
    # (More passive and camping opponents than the gym runs had: in a big building they are the lesson in going
    # to find someone, which self-play alone does not teach: two copies wait for each other.)
    3: {"bots": [0.12, 0.03, 0.03, 0.02, 0.09, 0.12], "self": 0.19, "snap": 0.31, "near": 0.03, "random": 0.47},
}
EXPL_SHARE_OF_MAIN = 0.12      # of the main pilot's duels, against the live exploiters (once there are any)


class Trainer:
    def __init__(self, args):
        self.args = args
        self.dev = "cuda"
        os.makedirs(args.out, exist_ok=True)
        self.c = Consts()              # the airframe and gun constants (the same in every venue)
        self.cfg = Config(banks=parse_banks(args.banks), seed=args.seed, obs_delay=args.obs_delay, act_every=args.act_every, jerk_cost=args.jerk_cost, clock_reward=args.clock_reward,
                          ground_cost=args.ground_cost, clock_penalty=args.clock_penalty, slide_knock=args.slide_knock, bump_cost=args.bump_cost,
                          start_fx=args.start_fx, start_hurt=args.start_hurt, hear=args.hear, hints=args.hints, pickups=args.pickups,
                          rule_venues=[x for x in args.rule_venues.split(",") if x], home_rules=args.home_rules)
        self.env = DogfightEnv(self.c, self.cfg, self.dev)
        self.bots = Bots(self.env)
        # The game's fallback navigator (net_pilot.gd _assist), here too: a pilot out of sight for 6 s without getting
        # 2 m closer is flown along the route to its opponent by a scripted follower until it has it in sight.
        # Those steps are not the pilot's own and are left out of its training.
        self.navbot = Bots(self.env)
        self.navbot.omni = True
        self.navbot.style[:] = 3
        self.navbot.skill[:] = 0.6
        N = self.env.N
        self.nc_t = torch.zeros(N, device=self.dev)
        self.nc_best = torch.full((N,), 1e9, device=self.dev)
        self.nav_on = torch.zeros(N, dtype=torch.bool, device=self.dev)
        self.legacy = None
        if args.legacy:
            jd = json.load(open(args.legacy))
            la = Actor(hid=jd["layers"][0]["n_out"], n_in=jd["obs_dim"]).to(self.dev)
            with torch.no_grad():
                for lin, L in zip((la.l1, la.l2, la.out), jd["layers"]):
                    lin.weight.copy_(torch.tensor(L["w"]).view(L["n_out"], L["n_in"]))
                    lin.bias.copy_(torch.tensor(L["b"]))
                la.logstd.copy_(torch.tensor(jd["logstd"]).clamp(math.log(0.05), 0.0))
            self.legacy = la
        B = self.env.B
        self.L = [Learner(args, self.dev, args.ent)] + [Learner(args, self.dev, args.expl_ent) for _ in range(args.exploiters)]
        self.expl_on = False
        self.expl_born = [0] * args.exploiters
        self.expl_wr = [0.0] * args.exploiters
        self.block = torch.zeros(B, dtype=torch.long, device=self.dev)       # which learner flies whoop 0 of each duel
        self.kind = torch.zeros(B, dtype=torch.long, device=self.dev)
        self.slots = [None] * args.slots
        self.slot_id = [-1] * args.slots
        self.pool = []                            # [{"id", "iter", "state", "wr", "fixed"?, "tag"?}]
        self.newest_id = -1
        self.next_snap_id = 0
        self.stage = 1
        self.stage_iter = 0
        self.it = 0
        self.samples = 0
        self.since_snap = 0
        self.ema = {"dealt": 0.0, "bot_wr": 0.0, "latest_wr": 0.5}
        self.train_secs = 0.0
        os.makedirs(args.out, exist_ok=True)
        if args.resume:
            self.load(args.resume)
        for path in [x for x in args.extra_pool.split(",") if x]:
            d = torch.load(path, map_location=self.dev, weights_only=False)
            st = d["L"][0]["actor"] if "L" in d else (d["actor"] if "actor" in d else d)
            self.pool.append({"id": self.next_snap_id, "iter": -1, "state": st, "wr": 0.5, "fixed": True, "tag": os.path.basename(path)})
            self.next_snap_id += 1
        if args.stage:
            self.stage = args.stage
        self._apply_stage()
        self.assign(torch.ones(B, dtype=torch.bool, device=self.dev))
        self.obs = self.env.observe()

    @property
    def main(self):
        return self.L[0]

    # -----------------------------------------------------------------------------
    def _apply_stage(self):
        st = STAGES[self.stage]
        a = self.args
        self.cfg.near_spawn = st["near"]
        self.cfg.random_spawn = st["random"]
        self.cfg.hidden_spawn = a.hidden_spawn if self.stage == 3 else 0.0
        self.cfg.shape = 1.0 if self.stage < 3 else max(0.0, 1.0 - self.stage_iter / float(a.anneal))
        if a.versus and self.stage == 3:
            probs = [0.0] * N_STYLES + [0.0, 1.0, 0.0]
        else:
            ex = EXPL_SHARE_OF_MAIN if (self.expl_on and st["snap"] > 0) else 0.0
            probs = [x * (1.0 - ex) for x in st["bots"]] + [st["self"] * (1.0 - ex), (st["snap"] if self.pool else 0.0) * (1.0 - ex), ex]
            if st["snap"] > 0 and not self.pool:
                probs[N_STYLES] += st["snap"] * (1.0 - ex)
        self.kind_probs = torch.tensor(probs, device=self.dev)
        # Exploiters get the last --expl_share of the duels, split evenly.
        B = self.env.B
        blk = torch.zeros(B, dtype=torch.long, device=self.dev)
        if self.expl_on:
            n_each = int(B * a.expl_share / max(a.exploiters, 1))
            for j in range(a.exploiters):
                blk[B - (j + 1) * n_each:B - j * n_each] = j + 1
        self.block = blk

    def assign(self, mask):
        """Draw the opponent kind for the duels that are starting."""
        idx = mask.nonzero().squeeze(-1)
        k = idx.numel()
        if k == 0:
            return
        a = self.args
        pick = torch.multinomial(self.kind_probs, k, replacement=True)
        kind = torch.where(pick < N_STYLES, pick + K_BOT, torch.where(pick == N_STYLES, torch.zeros_like(pick),
                           torch.where(pick == N_STYLES + 1, K_SNAP + torch.randint(0, a.slots, (k,), device=self.dev),
                                       K_EXPL + torch.randint(0, max(a.exploiters, 1), (k,), device=self.dev))))
        if self.legacy is not None and self.stage == 3:
            # In the gym, a share of the rounds are against the Original itself.
            gym = (self.env.geo.home[idx] == 0) & (self.block[idx] == 0) & (torch.rand(k, device=self.dev) < a.legacy_share)
            kind = torch.where(gym, torch.full_like(kind, K_LEG), kind)
        self.kind[idx] = kind
        self.bots.reset(idx * 2 + 1, (kind - K_BOT).clamp(0, N_STYLES - 1))

    def refresh_slots(self):
        """League members into the opponent slots: the newest, then half uniformly, half the ones we lose to."""
        if not self.pool:
            return
        own = [p for p in self.pool if not p.get("fixed")]
        for j in range(self.args.slots):
            if j == 0 and own:
                e = own[-1]
            elif j % 2 == 0:
                e = random.choice(self.pool)
            else:
                e = random.choices(self.pool, weights=[(1.0 - p["wr"]) ** 2 + 0.02 for p in self.pool])[0]
            if self.slot_id[j] != e["id"]:
                self.slots[j] = make_actor(e["state"], self.dev)
                self.slot_id[j] = e["id"]

    def add_snapshot(self, state=None, tag="main"):
        mine = state is None
        state = {k: v.clone() for k, v in (self.main.actor.state_dict() if mine else state).items()}
        self.pool.append({"id": self.next_snap_id, "iter": self.it, "state": state, "wr": 0.5, "tag": tag})
        if mine:
            self.newest_id = self.next_snap_id
            self.since_snap = 0
            self.ema["latest_wr"] = 0.5
        self.next_snap_id += 1
        if len(self.pool) > self.args.pool:
            free = [j for j in range(2, len(self.pool) // 2 + 2) if not self.pool[j].get("fixed")]
            if free:
                self.pool.pop(random.choice(free))

    def reset_exploiter(self, j):
        """Freeze exploiter j into the league and restart it from the main pilot."""
        e = self.L[j + 1]
        if self.expl_wr[j] > 0.3:              # only the ones that found something are worth keeping
            self.add_snapshot(e.actor.state_dict(), tag="exploiter")
        e.actor.load_state_dict(self.main.actor.state_dict())
        e.critic.load_state_dict(self.main.critic.state_dict())
        with torch.no_grad():
            e.actor.logstd.clamp_(min=-1.0)    # room to try something else
        e.new_opt()
        self.expl_born[j] = self.it
        self.expl_wr[j] = 0.0

    # -----------------------------------------------------------------------------
    def shaping(self, prev_dist):
        """Early help, annealed to nothing: gun near the target while it is in sight, closing in while it is not."""
        env, c = self.env, self.c
        s = env.s
        if self.cfg.shape <= 0.0:
            return self.seek(prev_dist)
        import flight as F
        rel = s["p"][env.opp] - s["p"]
        dist = rel.norm(dim=-1).clamp(min=1e-6)
        gd = F.gun_dir(c, s)
        ang = torch.acos(((gd * rel).sum(-1) / dist).clamp(-1, 1))
        r = 0.004 * torch.exp(-(ang / 0.25) ** 2) * env.los.float()
        route = env.nav.dist(s["p"], s["p"][env.opp])           # along the venue's shortest route, not through walls
        r = r + 0.01 * (prev_dist - route).clamp(-1.0, 1.0) * (~env.los).float()
        return r * self.cfg.shape + self.args.seek * (prev_dist - route).clamp(-1.0, 1.0) * (~env.los).float(), route

    def seek(self, prev_dist):
        """Permanent, for big spaces: a little for every metre closer along the route while the opponent is out
        of sight (and the same taken back for every metre further: nothing is gained by pacing up and down)."""
        env = self.env
        route = env.nav.dist(env.s["p"], env.s["p"][env.opp])
        return self.args.seek * (prev_dist - route).clamp(-1.0, 1.0) * (~env.los).float(), route

    def rollout(self):
        env, args = self.env, self.args
        T, N, B = args.horizon, env.N, env.B
        dev = self.dev
        buf = {"obs": torch.zeros(T, N, OBS_DIM, device=dev), "cobs": torch.zeros(T, N, OBS_DELAYED + PRIV_DIM + ACT_DIM, device=dev),
               "act": torch.zeros(T, N, ACT_DIM, device=dev), "logp": torch.zeros(T, N, device=dev), "val": torch.zeros(T + 1, N, device=dev),
               "rew": torch.zeros(T, N, device=dev), "done": torch.zeros(T, N, device=dev), "own": torch.full((T, N), -1, dtype=torch.long, device=dev),
               "nav": torch.zeros(T, N, dtype=torch.bool, device=dev)}
        nav_frac = 0.0
        keys = ("n", "win", "loss", "dealt", "taken", "shots", "hits", "bumps", "knocks", "ground", "len", "timeout", "pickups", "hot")
        ep = {k: torch.zeros(40, device=dev) for k in keys}
        aim_frac = fire_frac = 0.0
        vs = torch.zeros(len(env.geo.banks), 5, device=dev)
        prev_dist = env.nav.dist(env.s["p"], env.s["p"][env.opp])
        is_a1 = (env.ar % 2 == 1)
        shot_cost = args.shot_cost + (args.shot_cost_end - args.shot_cost) * min(1.0, self.it / float(max(args.shot_ramp, 1))) if args.shot_cost_end > 0 else args.shot_cost
        nL = len(self.L)
        for t in range(T):
            obs, cobs = self.obs
            with torch.no_grad():
                cin = torch.cat([cobs, env.last_act], -1)
                kind_n = self.kind.repeat_interleave(2)
                blk_n = self.block.repeat_interleave(2)
                # Who owns each whoop's experience: whoop 0 -> its duel's learner; whoop 1 -> the main pilot in its mirror duels.
                own = torch.where(~is_a1, blk_n, torch.where((blk_n == 0) & (kind_n == K_SELF), torch.zeros_like(blk_n), torch.full_like(blk_n, -1)))
                # Who flies whoop 1 otherwise: in an exploiter's duel the main pilot; else by kind.
                fly = torch.where(own >= 0, own, torch.where(is_a1 & (blk_n > 0), torch.zeros_like(blk_n),
                                  torch.where(is_a1 & (kind_n >= K_EXPL) & (kind_n < K_LEG), kind_n - K_EXPL + 1, torch.full_like(blk_n, -1))))
                act = torch.zeros(N, ACT_DIM, device=dev)
                raw = torch.zeros(N, ACT_DIM, device=dev)
                logp = torch.zeros(N, device=dev)
                val = torch.zeros(N, device=dev)
                for li in range(nL if self.expl_on else 1):
                    m = (fly == li).nonzero().squeeze(-1)
                    if m.numel() == 0:
                        continue
                    a_, r_, lp_ = self.L[li].actor.sample(obs[m])
                    act[m], raw[m], logp[m] = a_, r_, lp_
                    val[m] = self.L[li].critic(cin[m])
                bot_m = (fly < 0) & (kind_n >= K_BOT) & (kind_n < K_SNAP)
                if bot_m.any():
                    act = torch.where(bot_m.unsqueeze(-1), self.bots.act(), act)
                for j in range(args.slots):
                    m = ((fly < 0) & (kind_n == K_SNAP + j)).nonzero().squeeze(-1)
                    if m.numel() and self.slots[j] is not None:
                        # League members fly nearly as they would in the game (which takes the most likely action),
                        # not with their training noise: a noisy copy is a much weaker opponent than the real thing.
                        act[m] = self.slots[j].sample(obs[m], temperature=args.pool_temp)[0]
                nav_m = torch.zeros(N, dtype=torch.bool, device=dev)
                if args.nav_assist:
                    dist = (env.s["p"] - env.s["p"][env.opp]).norm(dim=-1)
                    contact = env.los | (dist < torch.where(self.nav_on, 2.5, 5.0))
                    closer = dist < self.nc_best - 2.0
                    self.nc_best = torch.where(contact | closer, dist, self.nc_best)
                    self.nc_t = torch.where(contact | closer, torch.zeros_like(self.nc_t), self.nc_t + self.cfg.act_every * self.c.dt)
                    self.nav_on = ~contact & (self.nav_on | (self.nc_t >= 6.0))
                    nav_m = self.nav_on & ~bot_m & (kind_n < K_LEG) & (env.hold <= 0.0)
                    if nav_m.any():
                        self.navbot.timer[:] = 1.0
                        act = torch.where(nav_m.unsqueeze(-1), self.navbot.act(), act)
                    nav_frac += (nav_m & (own == 0)).float().sum().item() / max((own == 0).float().sum().item(), 1.0)
                if self.legacy is not None:
                    m = ((fly < 0) & (kind_n == K_LEG)).nonzero().squeeze(-1)
                    if m.numel():
                        act[m] = self.legacy.sample(env.legacy_obs(m), temperature=args.pool_temp)[0]
                hits_before = env.ep_hits.clone()
                pk_before = env.ep_pickups.clone()
                rew, done, info = env.step(act)
                sh, prev_dist = self.shaping(prev_dist)
                # Trigger discipline: every round fired costs a little (rising over the run; more when fired blind),
                # a hit pays a bonus on top of its damage, having the enemy in view and not shooting costs,
                # and every decision of an undecided round costs a trickle.
                fired = (env.since_shot < self.cfg.act_every * self.c.dt - 1e-6).float()
                rew = rew + sh + args.hit_bonus * (env.ep_hits - hits_before) + args.pickup_bonus * (env.ep_pickups - pk_before) - shot_cost * fired - args.blind_cost * fired * (~env.los).float() \
                    - args.idle_cost * (env.los & ~env.fire & ~env.overheated).float() - args.time_cost \
                    - args.lurk_cost * (~env.los & (env.unseen_t > 3.0) & (env.s["v"].norm(dim=-1) < 1.0)).float()
            buf["obs"][t], buf["cobs"][t], buf["act"][t], buf["logp"][t], buf["val"][t] = obs, cin, raw, logp, val
            buf["rew"][t] = rew
            buf["done"][t] = done.repeat_interleave(2).float()
            buf["own"][t] = own
            buf["nav"][t] = nav_m
            m0 = (own == 0)
            aim_frac += (env.aim & m0).float().sum().item() / max(m0.float().sum().item(), 1.0)
            fire_frac += (env.fire & m0).float().sum().item() / max(m0.float().sum().item(), 1.0)
            if done.any():
                idx = done.nonzero().squeeze(-1)
                kd = self.kind[idx]
                bk = self.block[idx]
                w = info["win"].view(-1, 2)[idx, 0]
                to = info["timeout"][idx]
                ld = info["lead"].view(-1, 2)[idx, 0]
                res = torch.where(to, 0.5 + 0.25 * ld, 0.5 + 0.5 * w)       # 1 win .. 0 loss (a clock lead counts 0.75)
                # Rows: 0 self, 1..6 bots, 10 league, 11.. live exploiters (as the main's opponents), 20.. exploiter j's own duels.
                kk = torch.where(kd == K_LEG, torch.full_like(kd, 39), torch.where(bk > 0, 19 + bk, torch.where(kd >= K_EXPL, kd - K_EXPL + 11, torch.where(kd >= K_SNAP, torch.full_like(kd, 10), kd))))
                a0 = idx * 2
                for name, v in (("n", torch.ones_like(res)), ("win", (res > 0.6).float()), ("loss", (res < 0.4).float()), ("dealt", env.ep_dealt[a0]), ("taken", env.ep_dealt[a0 + 1]),
                                ("shots", env.ep_shots[a0]), ("hits", env.ep_hits[a0]), ("bumps", env.ep_bumps[a0]), ("knocks", env.ep_knocks[a0]), ("ground", env.ep_ground[a0]), ("pickups", env.ep_pickups[a0]), ("hot", env.ep_hot[a0]),
                                ("len", env.ep_len[idx]), ("timeout", to.float())):
                    ep[name].index_add_(0, kk, v)
                # ... and the main pilot's results by where it fought (each bank of arenas).
                for bi, bank in enumerate(env.geo.banks):
                    mb = (idx >= bank.b0) & (idx < bank.b1) & (bk == 0)
                    if mb.any():
                        vs[bi] += torch.stack([mb.float().sum(), (res[mb] > 0.6).float().sum(), to[mb].float().sum(), env.ep_los[a0][mb].sum(), env.ep_len[idx][mb].sum()])
                for j in range(args.slots):
                    m = (bk == 0) & (kd == K_SNAP + j)
                    if m.any() and self.slot_id[j] >= 0:
                        r_mean = res[m].mean().item()
                        for e in self.pool:
                            if e["id"] == self.slot_id[j]:
                                e["wr"] = 0.9 * e["wr"] + 0.1 * r_mean
                                if e["id"] == self.newest_id:
                                    self.ema["latest_wr"] = 0.8 * self.ema["latest_wr"] + 0.2 * r_mean
                for j in range(args.exploiters):
                    m = bk == j + 1
                    if m.any():
                        self.expl_wr[j] = 0.95 * self.expl_wr[j] + 0.05 * res[m].mean().item()
                env.reset(done)
                self.assign(done)
                both = torch.stack([idx * 2, idx * 2 + 1], -1).reshape(-1)
                self.nc_t[both] = 0.0
                self.nc_best[both] = 1e9
                self.nav_on[both] = False
                prev_dist[both] = env.nav.dist(env.s["p"], env.s["p"][env.opp])[both]
            self.obs = env.observe()
        with torch.no_grad():
            obs, cobs = self.obs
            cin = torch.cat([cobs, env.last_act], -1)
            own = buf["own"][T - 1]
            for li in range(nL if self.expl_on else 1):
                m = (own == li).nonzero().squeeze(-1)
                if m.numel():
                    buf["val"][T][m] = self.L[li].critic(cin[m])
        stats = {k: v.tolist() for k, v in ep.items()}
        stats["aim_frac"] = aim_frac / T
        stats["fire_frac"] = fire_frac / T
        stats["banks"] = vs.tolist()
        stats["nav_frac"] = nav_frac / T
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
            nxt = torch.cat([buf["obs"][1:], buf["obs"][-1:]], 0)
            same = torch.cat([1.0 - buf["done"][:-1], torch.zeros(1, N, device=self.dev)], 0)
        out = {}
        for li in range(len(self.L) if self.expl_on else 1):
            Lr = self.L[li]
            keep = ((buf["own"] == li) & ~buf["nav"]).reshape(-1)
            f = lambda x: x.reshape(T * N, *x.shape[2:])[keep]
            obs, cobs, act, logp_old, ad, rt, nobs, sm = f(buf["obs"]), f(buf["cobs"]), f(buf["act"]), f(buf["logp"]), f(adv), f(ret), f(nxt), f(same)
            ad = (ad - ad.mean()) / (ad.std() + 1e-8)
            M = obs.shape[0]
            mbs = args.minibatches if li == 0 else max(1, args.minibatches // 2)
            mb = M // mbs
            info = {"kl": 0.0, "vloss": 0.0, "ent": 0.0, "smooth": 0.0}
            n_up = 0
            stop = False
            params = list(Lr.actor.parameters()) + list(Lr.critic.parameters())
            for epoch in range(args.epochs):
                perm = torch.randperm(M, device=self.dev)
                for i in range(mbs):
                    ii = perm[i * mb:(i + 1) * mb]
                    o = Lr.actor(obs[ii])
                    lp = Lr.actor.logp(o, act[ii, :4], act[ii, 4:])
                    ratio = torch.exp(lp - logp_old[ii])
                    a = ad[ii]
                    pl = -torch.min(ratio * a, ratio.clamp(1 - args.clip, 1 + args.clip) * a).mean()
                    ent = Lr.actor.entropy(o).mean()
                    vl = 0.5 * ((Lr.critic(cobs[ii]) - rt[ii]) ** 2).mean()
                    # Smooth hands (after CAPS, Mysore et al. 2021): the mean action should not jump between
                    # consecutive observations. A property of the policy, so exploration noise is not punished.
                    o2 = Lr.actor(nobs[ii])
                    d1 = ((o[:, :4].clamp(-1, 1) - o2[:, :4].clamp(-1, 1)) ** 2).sum(-1)
                    d2 = ((torch.sigmoid(o[:, 4:]) - torch.sigmoid(o2[:, 4:])) ** 2).sum(-1)
                    smooth = ((d1 + 0.5 * d2) * sm[ii]).mean()
                    loss = pl + args.vf * vl - Lr.ent * ent + args.smooth * smooth
                    Lr.opt.zero_grad(set_to_none=True)
                    loss.backward()
                    nn.utils.clip_grad_norm_(params, 1.0)
                    Lr.opt.step()
                    with torch.no_grad():
                        # Keep the noise scale inside what sample() uses: otherwise the entropy bonus
                        # can push it past the clamp for ever (it did, in the second run, for the throttle).
                        Lr.actor.logstd.clamp_(math.log(0.05), 0.0)
                    with torch.no_grad():
                        kl = (logp_old[ii] - lp).mean().item()
                    info["kl"] += kl
                    info["vloss"] += vl.item()
                    info["ent"] += ent.item()
                    info["smooth"] += smooth.item()
                    n_up += 1
                    if kl > args.kl_stop:
                        stop = True
                        break
                if stop:
                    break
            for k in info:
                info[k] /= max(n_up, 1)
            info["samples"] = M
            if li == 0:
                out = info
                out["rew"] = buf["rew"].reshape(-1)[keep].mean().item()
        return out

    # -----------------------------------------------------------------------------
    def curriculum(self, stats):
        n = stats["n"]
        e = self.ema
        a = self.args
        tot = sum(n[:11])
        if tot > 0:
            e["dealt"] = 0.9 * e["dealt"] + 0.1 * sum(stats["dealt"][:11]) / tot / 100.0
        nb = sum(n[K_BOT + 1:K_BOT + N_STYLES])
        if nb > 0:
            e["bot_wr"] = 0.9 * e["bot_wr"] + 0.1 * sum(stats["win"][K_BOT + 1:K_BOT + N_STYLES]) / nb
        self.stage_iter += 1
        self.since_snap += 1
        if self.stage == 1 and e["dealt"] > 0.6 and self.stage_iter > 20:
            self.stage, self.stage_iter = 2, 0
        elif self.stage == 2 and e["bot_wr"] > 0.65 and self.stage_iter > 30:
            self.stage, self.stage_iter = 3, 0
            if not a.versus:
                self.add_snapshot()
        elif self.stage == 3 and not a.versus:
            if (e["latest_wr"] > 0.6 and self.since_snap >= a.snap_min) or self.since_snap >= a.snap_max:
                self.add_snapshot()
            if a.exploiters and not self.expl_on and self.stage_iter >= a.expl_start:
                self.expl_on = True
                for j in range(a.exploiters):
                    self.reset_exploiter(j)
                    self.expl_born[j] = self.it - j * a.expl_period // a.exploiters      # staggered
            elif self.expl_on:
                for j in range(a.exploiters):
                    if self.it - self.expl_born[j] >= a.expl_period:
                        self.reset_exploiter(j)
        self._apply_stage()
        if self.stage == 3 and (self.it % 5 == 0 or self.slots[0] is None):
            self.refresh_slots()

    def save(self, name="latest.pt"):
        tmp = os.path.join(self.args.out, name + ".tmp")
        torch.save({"L": [l.state() for l in self.L], "pool": self.pool, "next_snap_id": self.next_snap_id, "newest_id": self.newest_id, "stage": self.stage,
                    "stage_iter": self.stage_iter, "it": self.it, "samples": self.samples, "ema": self.ema, "since_snap": self.since_snap, "train_secs": self.train_secs,
                    "expl_on": self.expl_on, "expl_born": self.expl_born, "expl_wr": self.expl_wr}, tmp)
        os.replace(tmp, os.path.join(self.args.out, name))

    def load(self, path):
        d = torch.load(path, map_location=self.dev, weights_only=False)
        for l, st in zip(self.L, d["L"]):
            l.load(st)
            for g in l.opt.param_groups:
                g["lr"] = self.args.lr
        self.pool = d["pool"]
        for k in ("next_snap_id", "newest_id", "stage", "stage_iter", "it", "samples", "ema", "since_snap", "train_secs", "expl_on"):
            setattr(self, k, d[k])
        n = self.args.exploiters
        self.expl_born = (d["expl_born"] + [self.it] * n)[:n]
        self.expl_wr = (d["expl_wr"] + [0.0] * n)[:n]

    def run(self):
        args = self.args
        log = open(os.path.join(args.out, "log.jsonl"), "a")
        names = {0: "self", 10: "league", 39: "orig"}
        names.update({K_BOT + i: "bot%d" % i for i in range(N_STYLES)})
        names.update({11 + j: "vsx%d" % j for j in range(args.exploiters)})
        names.update({20 + j: "x%d" % j for j in range(args.exploiters)})
        t_run = time.time()
        while True:
            t0 = time.time()
            buf, stats = self.rollout()
            t1 = time.time()
            info = self.update(buf)
            del buf
            self.it += 1
            self.samples += info["samples"]
            self.curriculum(stats)
            if args.regen_every and self.it % args.regen_every == 0:
                # New arenas in place of some of the procedural ones (their duels start again).
                m = self.env.regen(args.regen_n)
                self.assign(m)
                self.obs = self.env.observe()
            self.train_secs += time.time() - t0
            row = {"it": self.it, "stage": self.stage, "samples": self.samples, "hours": self.train_secs / 3600.0, "shape": self.cfg.shape, "pool": len(self.pool),
                   "ema": dict(self.ema), "logstd": self.main.actor.logstd.tolist(), "t_roll": t1 - t0, "t_upd": time.time() - t1, "expl_wr": list(self.expl_wr)}
            row.update(info)
            row["aim_frac"], row["fire_frac"], row["nav_frac"] = stats["aim_frac"], stats["fire_frac"], stats["nav_frac"]
            per = {}
            for k, nm in names.items():
                n = stats["n"][k]
                if n > 0:
                    per[nm] = {"n": n, "win": stats["win"][k] / n, "loss": stats["loss"][k] / n, "dealt": stats["dealt"][k] / n, "taken": stats["taken"][k] / n,
                               "acc": stats["hits"][k] / max(stats["shots"][k], 1.0), "shots": stats["shots"][k] / n, "bumps": stats["bumps"][k] / n, "knocks": stats["knocks"][k] / n, "pickups": stats["pickups"][k] / n, "hot": stats["hot"][k] / max(stats["len"][k], 1.0),
                               "ground": stats["ground"][k] / max(stats["len"][k], 1.0), "len": stats["len"][k] / n, "timeout": stats["timeout"][k] / n}
            row["per"] = per
            row["banks"] = {(bk.home or "proc"): {"n": v[0], "win": v[1] / max(v[0], 1), "timeout": v[2] / max(v[0], 1), "los": v[3] / max(v[4], 1)} for bk, v in zip(self.env.geo.banks, stats["banks"])}
            log.write(json.dumps(row) + "\n")
            log.flush()
            if self.it % 20 == 0 or self.it < 3:
                s = " ".join("%s %.2f" % (nm, p["win"]) for nm, p in per.items())
                s += " | " + " ".join("%s w%.2f t%.2f l%.2f" % (nm, b["win"], b["timeout"], b["los"]) for nm, b in row["banks"].items())
                print("it %d st %d %.2fh rew %.4f kl %.4f ent %.2f aim %.2f fire %.2f nav %.2f pool %d | %s" % (
                    self.it, self.stage, self.train_secs / 3600.0, info["rew"], info["kl"], info["ent"], stats["aim_frac"], stats["fire_frac"], stats["nav_frac"], len(self.pool), s), flush=True)
            if self.it % 25 == 0:
                self.save()
            if self.it % 250 == 0:
                self.save("ckpt_%06d.pt" % self.it)
            if (time.time() - t_run) / 3600.0 > args.hours or (args.iters and self.it >= args.iters) or os.path.exists(os.path.join(args.out, "STOP")):
                break
        self.save()
        print("done: it %d, %.2f h" % (self.it, self.train_secs / 3600.0), flush=True)


def parse_banks(spec):
    out = []
    for row in spec.split(","):
        b = row.split(":")
        out.append(("proc", int(b[1]), int(b[2])) if b[0] == "proc" else (b[0], int(b[1])))
    return out


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", required=True)
    ap.add_argument("--resume", default="")
    ap.add_argument("--banks", default="proc:256:48,gym:2048,mansion:2048", help="where the duels are fought: proc:<layouts>:<duels each> and <venue>:<duels> (gym, mansion, neon)")
    ap.add_argument("--seed", type=int, default=0)
    ap.add_argument("--regen_every", type=int, default=10, help="every this many iterations, --regen_n procedural arenas are replaced by new ones")
    ap.add_argument("--regen_n", type=int, default=32)
    ap.add_argument("--hear", type=float, default=0.8, help="share of pilots that hear the opponent through walls")
    ap.add_argument("--hints", type=float, default=0.7, help="share of pilots that get route hints")
    ap.add_argument("--pickups", type=float, default=0.8, help="share of rounds with pickups in play")
    ap.add_argument("--rule_venues", default="gym,mansion", help="rule rows used as they are in some duels (the rest are random)")
    ap.add_argument("--home_rules", type=float, default=0.6)
    ap.add_argument("--seek", type=float, default=0.004, help="per metre closer along the route while the opponent is out of sight (not annealed)")
    ap.add_argument("--hid", type=int, default=HID)
    ap.add_argument("--nav_assist", type=int, default=1, help="the game's fallback navigator in training too (0: off)")
    ap.add_argument("--legacy", default="", help="weights JSON of the gym's Original (72 inputs): a frozen opponent in --legacy_share of the gym's rounds")
    ap.add_argument("--legacy_share", type=float, default=0.35)
    ap.add_argument("--lurk_cost", type=float, default=0.004, help="per decision spent out of sight for over 3 s and near enough standing still (waiting for the other to come is a draw that helps nobody)")
    ap.add_argument("--versus", default="", help="exploitability check: after stages 1 and 2, play only this frozen checkpoint")
    ap.add_argument("--hours", type=float, default=3.0)
    ap.add_argument("--iters", type=int, default=0)
    ap.add_argument("--stage", type=int, default=0)
    ap.add_argument("--horizon", type=int, default=32)
    ap.add_argument("--epochs", type=int, default=3)
    ap.add_argument("--minibatches", type=int, default=4)
    ap.add_argument("--lr", type=float, default=3e-4)
    ap.add_argument("--gamma", type=float, default=0.996)
    ap.add_argument("--lam", type=float, default=0.95)
    ap.add_argument("--clip", type=float, default=0.2)
    ap.add_argument("--vf", type=float, default=1.0)
    ap.add_argument("--ent", type=float, default=0.006)
    ap.add_argument("--kl_stop", type=float, default=0.03)
    ap.add_argument("--anneal", type=int, default=400)
    ap.add_argument("--slots", type=int, default=6)
    ap.add_argument("--pool", type=int, default=48)
    ap.add_argument("--snap_min", type=int, default=40)
    ap.add_argument("--snap_max", type=int, default=150)
    ap.add_argument("--obs_delay", type=int, default=2)
    ap.add_argument("--act_every", type=int, default=3)
    ap.add_argument("--smooth", type=float, default=0.05)
    ap.add_argument("--jerk_cost", type=float, default=0.0005)
    ap.add_argument("--bump_cost", type=float, default=0.05, help="per m/s of a hard knock (and of scraping, with --slide_knock)")
    # The owner's terms (defaults are the shipped ones): timeout = loss for both, hits pay, misses cost, staring costs.
    ap.add_argument("--clock_reward", type=float, default=0.25)
    ap.add_argument("--clock_penalty", type=float, default=1.0)
    ap.add_argument("--ground_cost", type=float, default=0.02)
    ap.add_argument("--slide_knock", type=float, default=3.0)
    ap.add_argument("--hit_bonus", type=float, default=0.05, help="extra reward per round that lands, on top of the damage it does (0.15)")
    ap.add_argument("--shot_cost", type=float, default=0.006)
    ap.add_argument("--shot_cost_end", type=float, default=0.016, help="ramp the per-round cost to this by --shot_ramp iterations (0: constant)")
    ap.add_argument("--shot_ramp", type=int, default=800)
    ap.add_argument("--blind_cost", type=float, default=0.01, help="extra cost per round fired with the enemy out of sight")
    ap.add_argument("--idle_cost", type=float, default=0.003, help="per decision with the enemy in sight and the trigger not pulled")
    ap.add_argument("--time_cost", type=float, default=0.0005, help="per decision of an undecided round")
    ap.add_argument("--hidden_spawn", type=float, default=0.25, help="stage 3: share of rounds that start out of sight with a stale last sighting")
    ap.add_argument("--pickup_bonus", type=float, default=0.1, help="for taking a pickup (also denies it to the other pilot)")
    ap.add_argument("--start_fx", type=float, default=0.3, help="chance a whoop starts a round already holding a pickup")
    ap.add_argument("--start_hurt", type=float, default=0.3, help="chance a whoop starts a round already hurt")
    ap.add_argument("--pool_temp", type=float, default=0.3, help="sampling temperature of frozen league members")
    ap.add_argument("--extra_pool", default="", help="checkpoints of other runs to keep in the league for good")
    # The league's exploiters.
    ap.add_argument("--exploiters", type=int, default=2)
    ap.add_argument("--expl_share", type=float, default=0.3, help="share of all duels flown by the exploiters")
    ap.add_argument("--expl_period", type=int, default=150, help="iterations before an exploiter is frozen into the league and restarted")
    ap.add_argument("--expl_start", type=int, default=120, help="stage-3 iterations before the exploiters join")
    ap.add_argument("--expl_ent", type=float, default=0.01)
    args = ap.parse_args()
    if args.versus:
        args.exploiters = 0
        args.extra_pool = args.versus
    torch.backends.cuda.matmul.allow_tf32 = True
    Trainer(args).run()


if __name__ == "__main__":
    main()

"""A batched, GPU dogfight: thousands of 1v1 duels in the gym at once.

Whoops fly flight.py (the game's flight model, validated against the real
airframe), collide with the gym's boxes (exported from arena_geo.gd), and
shoot pellets with the game's muzzle speed, rate of fire, spread and bloom.
One episode is one round: until a knockout or the clock runs out.

Indexing: N = 2 * B whoops; whoop n belongs to duel n // 2 and its opponent is n ^ 1.
The policy acts every `act_every` physics ticks (60 Hz) and its last action is held.

The observation layout here is THE specification; features/dogfight/net_pilot.gd
builds the same vector in the game (see OBS_LAYOUT and the parity test).
"""
import math
import torch
import flight as F

# ---- Observation layout (index ranges into the vector) --------------------------------
OBS_DELAYED = 66          # everything the pilot sees, `obs_delay` policy steps late
ACT_DIM = 6               # forward, right, turn, up (or gimbal in aim mode), aim button, fire
OBS_DIM = OBS_DELAYED + ACT_DIM     # the last action is appended fresh (a pilot knows their own hands)
N_RAYS = 26
RAY_RANGE = 10.0
PRIV_DIM = 12             # extra inputs for the critic only (true state of the opponent)
OBS_LAYOUT = """
 0..2   own velocity in the heading frame (right, up, back) / 10
 3..5   world up in the body frame
 6..8   angular velocity in the body frame / 10
 9      height / 12
 10     own hit points / max
 11     opponent hit points / max
 12     motor thrust (-1..1)
 13     gun gimbal (cam_pitch_add, rad)
 14     aim mode held (0/1)
 15     gun cooldown (0..1 of the time between rounds)
 16     gun bloom (0..1)
 17     hit points lost recently (decays 18/s, as the game's recent_damage) / 50
 18     opponent in line of sight (0/1)
 19..21 direction to the opponent (or to where it was last seen), heading frame
 22     distance to that / 20
 23..25 opponent velocity in the heading frame / 10 (0 when not in sight)
 26..28 that direction in the gun's frame (right, up, back): the crosshair is (0, 0, -1)
 29..31 opponent's gun direction in the heading frame (0 when not in sight)
 32     how squarely the opponent's gun is on us, -1..1 (0 when not in sight)
 33     seconds since the opponent was in sight / 10 (capped at 1)
 34..59 26 range rays in the heading frame, 1 - distance / 10 m
 60     time left / 40 (capped at 1)
 61..63 own position / (20, 12, 12)
 64..65 sin, cos of own heading
 66..71 the last action (forward, right, turn, up, aim, fire), not delayed
"""


def ray_dirs():
    """The 26 ray directions in the heading frame (x right, y up, -z forward)."""
    out = []
    for i in range(12):
        az = math.radians(30.0 * i)
        out.append((math.sin(az), 0.0, -math.cos(az)))
    for el_deg, off in ((40.0, 0.0), (-40.0, 30.0)):
        el = math.radians(el_deg)
        for i in range(6):
            az = math.radians(60.0 * i + off)
            out.append((math.sin(az) * math.cos(el), math.sin(el), -math.cos(az) * math.cos(el)))
    out.append((0.0, 1.0, 0.0))
    out.append((0.0, -1.0, 0.0))
    return out


class Geometry:
    def __init__(self, c, dev):
        g = c.geo
        t = lambda x: torch.tensor(x, dtype=torch.float32, device=dev)

        def pack(boxes):
            C = t([b["c"] for b in boxes])
            Hh = t([b["size"] for b in boxes]) * 0.5
            Rb = torch.stack([t([b["bx"] for b in boxes]), t([b["by"] for b in boxes]), t([b["bz"] for b in boxes])], -1)
            return C, Hh, Rb
        solid = g["solid"]
        is_rot = [abs(b["bx"][0] - 1.0) > 1e-4 or abs(b["by"][1] - 1.0) > 1e-4 or abs(b["bz"][2] - 1.0) > 1e-4 for b in solid]
        aabb = [b for b, r in zip(solid, is_rot) if not r]
        obb = [b for b, r in zip(solid, is_rot) if r]
        self.aC, self.aH, _ = pack(aabb)
        self.aLo = self.aC - self.aH
        self.aHi = self.aC + self.aH
        self.oC, self.oH, self.oR = pack(obb)
        # Everything a body can bump into (the rope included), as oriented boxes.
        self.bC, self.bH, self.bR = pack(solid + g["thin"])
        self.hub = t(g["hazard_hub"])
        self.arm_h = t(g["hazard_boxes"][0]["size"]) * 0.5
        self.arm_rate = float(g["hazard_rate"])
        self.pads = t([p["p"] for p in g["pads"]])
        self.pad_yaw = t([p["yaw"] for p in g["pads"]])
        self.free = t(g["free"])
        self.cover = t(g["cover"])
        self.half = g["half"]

    def raycast(self, o, d, maxd, arm_ang=None):
        """Distance to the first box along rays o + t d (M,3), capped at maxd (M,) or a float.
        arm_ang (M,): the windmill arm's angle for each ray's arena, or None to ignore it."""
        M = o.shape[0]
        best = torch.full((M,), 1e9, device=o.device) if not torch.is_tensor(maxd) else maxd.clone()
        if not torch.is_tensor(maxd):
            best = torch.full((M,), float(maxd), device=o.device)
        ds = torch.where(d.abs() < 1e-8, torch.full_like(d, 1e-8), d)
        inv = 1.0 / ds
        # Axis-aligned boxes.
        t1 = (self.aLo.unsqueeze(0) - o.unsqueeze(1)) * inv.unsqueeze(1)
        t2 = (self.aHi.unsqueeze(0) - o.unsqueeze(1)) * inv.unsqueeze(1)
        tmin = torch.minimum(t1, t2).amax(-1)
        tmax = torch.maximum(t1, t2).amin(-1)
        hit = (tmin <= tmax) & (tmin >= 0.0)
        best = torch.minimum(best, torch.where(hit, tmin, torch.full_like(tmin, 1e9)).amin(-1))
        # Oriented boxes (the hoops' segments).
        ol = torch.einsum("kji,mkj->mki", self.oR, o.unsqueeze(1) - self.oC.unsqueeze(0))
        dl = torch.einsum("kji,mj->mki", self.oR, d)
        dl = torch.where(dl.abs() < 1e-8, torch.full_like(dl, 1e-8), dl)
        t1 = (-self.oH.unsqueeze(0) - ol) / dl
        t2 = (self.oH.unsqueeze(0) - ol) / dl
        tmin = torch.minimum(t1, t2).amax(-1)
        tmax = torch.maximum(t1, t2).amin(-1)
        hit = (tmin <= tmax) & (tmin >= 0.0)
        best = torch.minimum(best, torch.where(hit, tmin, torch.full_like(tmin, 1e9)).amin(-1))
        if arm_ang is not None:
            ol, dl = self._arm_local(o, arm_ang), self._arm_rot(d, arm_ang)
            dl = torch.where(dl.abs() < 1e-8, torch.full_like(dl, 1e-8), dl)
            t1 = (-self.arm_h - ol) / dl
            t2 = (self.arm_h - ol) / dl
            tmin = torch.minimum(t1, t2).amax(-1)
            tmax = torch.maximum(t1, t2).amin(-1)
            hit = (tmin <= tmax) & (tmin >= 0.0)
            best = torch.minimum(best, torch.where(hit, tmin, torch.full_like(tmin, 1e9)))
        return best

    def _arm_rot(self, v, ang):
        """World vector -> the windmill arm's frame (the arm is Ry(ang) at the hub)."""
        ca, sa = torch.cos(ang), torch.sin(ang)
        return torch.stack([ca * v[:, 0] - sa * v[:, 2], v[:, 1], sa * v[:, 0] + ca * v[:, 2]], -1)

    def _arm_unrot(self, v, ang):
        ca, sa = torch.cos(ang), torch.sin(ang)
        return torch.stack([ca * v[:, 0] + sa * v[:, 2], v[:, 1], -sa * v[:, 0] + ca * v[:, 2]], -1)

    def _arm_local(self, p, ang):
        return self._arm_rot(p - self.hub, ang)


class Config:
    def __init__(self, **kw):
        self.num_envs = 4096
        self.act_every = 3            # policy at 20 Hz
        self.obs_delay = 2            # policy steps: 100 ms
        self.round_time = (25.0, 50.0)   # seconds on the clock at the start of an episode
        self.body_radius = 0.07
        self.hit_radius = 0.67        # WHOOP_RADIUS + PELLET_HIT_PAD
        self.pellets = 12
        self.jerk_cost = 0.004        # per unit of squared stick change per step
        self.bump_cost = 0.02         # per m/s of impact
        self.shape = 1.0              # early shaping, annealed to 0 by the trainer
        self.obs_noise = 0.01
        self.phys_noise = 0.05        # +- fraction on thrust and drag, per whoop per episode
        self.random_spawn = 0.5       # share of episodes that start somewhere other than the pads
        self.near_spawn = 0.0         # share that start close, in sight (the first lesson)
        self.hidden_spawn = 0.0       # share that start out of each other's sight with only a rough idea where the other is
        self.hp_range = (60.0, 125.0)  # opponents' hit points (club pilots have 60..125)
        self.clock_reward = 0.5       # for leading on hit points when the clock runs out (0: a draw)
        self.clock_penalty = 0.0      # both lose this when a round runs out of time (nobody finished it)
        self.slide_knock = 0.0        # scraping along a surface faster than 1 m/s knocks the attitude and counts as a bump
        self.ground_cost = 0.0        # per decision spent resting or sliding on a surface (0.05 s)
        for k, v in kw.items():
            setattr(self, k, v)


class DogfightEnv:
    def __init__(self, c, cfg, device="cuda"):
        self.c = c
        self.cfg = cfg
        self.dev = device
        self.B = cfg.num_envs
        self.N = 2 * self.B
        self.geo = Geometry(c, device)
        N, B, dev = self.N, self.B, device
        z = lambda *s: torch.zeros(*s, device=dev)
        self.s = {"p": z(N, 3), "v": z(N, 3), "R": torch.eye(3, device=dev).repeat(N, 1, 1), "w": z(N, 3), "mt": z(N), "cam": z(N),
                  "wash_t": z(N), "thrust_scale": torch.ones(N, device=dev), "drag_scale": torch.ones(N, 1, device=dev)}
        self.hp = z(N)
        self.max_hp = torch.full((N,), 100.0, device=dev)
        self.cool = z(N)
        self.bloom = z(N)
        self.since_shot = torch.full((N,), 9.0, device=dev)
        self.recent = z(N)
        self.axes = z(N, 4)
        self.aim = torch.zeros(N, dtype=torch.bool, device=dev)
        self.fire = torch.zeros(N, dtype=torch.bool, device=dev)
        self.ground = torch.zeros(N, dtype=torch.bool, device=dev)
        self.last_act = z(N, ACT_DIM)
        self.last_seen = z(N, 3)
        self.unseen_t = z(N)
        self.los = torch.zeros(N, dtype=torch.bool, device=dev)
        self.time_left = z(B)
        self.arm = z(B)
        self.pp = z(N, cfg.pellets, 3)
        self.pv = z(N, cfg.pellets, 3)
        self.plife = z(N, cfg.pellets)
        self.pwall = z(N, cfg.pellets)
        self.pi = torch.zeros(N, dtype=torch.long, device=dev)
        self.obs_buf = z(cfg.obs_delay + 1, N, OBS_DELAYED)
        self.rays_local = torch.tensor(ray_dirs(), device=dev)
        self.ar = torch.arange(N, device=dev)
        self.opp = self.ar ^ 1
        # Per-episode statistics (read and cleared by the trainer).
        self.ep_dealt = z(N)
        self.ep_shots = z(N)
        self.ep_hits = z(N)
        self.ep_bumps = z(N)
        self.ep_ground = z(N)
        self.ep_len = z(B)
        self.rays = z(N, N_RAYS)
        self.reset(torch.ones(B, dtype=torch.bool, device=dev))

    # ---------------------------------------------------------------------------------
    def heading(self):
        """Yaw as whoop.gd reads it, and the heading frame's rows (right, up, back) as (N,3,3)."""
        R = self.s["R"]
        yaw = torch.atan2(R[:, 0, 2], R[:, 2, 2])
        cy, sy = torch.cos(yaw), torch.sin(yaw)
        zero, one = torch.zeros_like(cy), torch.ones_like(cy)
        # Basis(UP, yaw) columns: x = (cy, 0, -sy), y = (0, 1, 0), z = (sy, 0, cy); they are Hm's ROWS (world -> frame).
        Hm = torch.stack([torch.stack([cy, zero, -sy], -1), torch.stack([zero, one, zero], -1), torch.stack([sy, zero, cy], -1)], -2)
        return yaw, Hm

    def reset(self, mask):
        """Start new episodes in the duels where mask (B,) is set."""
        idx = mask.nonzero().squeeze(-1)
        k = idx.numel()
        if k == 0:
            return
        cfg, g, dev = self.cfg, self.geo, self.dev
        n0 = idx * 2
        n1 = n0 + 1
        both = torch.stack([n0, n1], -1).reshape(-1)
        # Pads: the duel's two (0 and 1), or any two different ones; either way round.
        pa = torch.randint(0, 4, (k,), device=dev)
        pb = (pa + torch.randint(1, 4, (k,), device=dev)) % 4
        duel = torch.rand(k, device=dev) < 0.6
        flip = torch.rand(k, device=dev) < 0.5
        pa = torch.where(duel, torch.where(flip, torch.ones_like(pa), torch.zeros_like(pa)), pa)
        pb = torch.where(duel, 1 - pa, pb)
        p0, p1 = g.pads[pa].clone(), g.pads[pb].clone()
        y0, y1 = g.pad_yaw[pa].clone(), g.pad_yaw[pb].clone()
        mt = torch.zeros(2 * k, device=dev)
        # Somewhere else in the gym, already flying.
        u = torch.rand(k, device=dev)
        rnd = u < cfg.random_spawn + cfg.near_spawn
        near = u < cfg.near_spawn
        nf = g.free.shape[0]
        f0 = g.free[torch.randint(0, nf, (k,), device=dev)]
        f1 = g.free[torch.randint(0, nf, (k,), device=dev)]
        if near.any():
            # Close and in sight: the best of a few candidates.
            cand = g.free[torch.randint(0, nf, (k, 24), device=dev)]
            d = (cand - f0.unsqueeze(1)).norm(dim=-1)
            o = f0.unsqueeze(1).expand(-1, 24, -1).reshape(-1, 3)
            dv = (cand.reshape(-1, 3) - o)
            dn = dv.norm(dim=-1).clamp(min=1e-6)
            clear = (g.raycast(o, dv / dn.unsqueeze(-1), dn) >= dn - 1e-4).reshape(k, 24)
            score = torch.where(clear & (d > 3.0) & (d < 13.0), torch.rand_like(d), torch.full_like(d, -1.0))
            pick = score.argmax(-1)
            f1n = cand[torch.arange(k, device=dev), pick]
            f1 = torch.where(near.unsqueeze(-1), f1n, f1)
        hidden = (u >= cfg.near_spawn) & (u < cfg.near_spawn + cfg.hidden_spawn)
        if hidden.any():
            cand = g.free[torch.randint(0, nf, (k, 24), device=dev)]
            d = (cand - f0.unsqueeze(1)).norm(dim=-1)
            o = f0.unsqueeze(1).expand(-1, 24, -1).reshape(-1, 3)
            dv = (cand.reshape(-1, 3) - o)
            dn = dv.norm(dim=-1).clamp(min=1e-6)
            clear = (g.raycast(o, dv / dn.unsqueeze(-1), dn) >= dn - 1e-4).reshape(k, 24)
            score = torch.where(~clear & (d > 5.0), torch.rand_like(d), torch.full_like(d, -1.0))
            f1h = cand[torch.arange(k, device=dev), score.argmax(-1)]
            f1 = torch.where(hidden.unsqueeze(-1), f1h, f1)
        p0 = torch.where(rnd.unsqueeze(-1), f0, p0)
        p1 = torch.where(rnd.unsqueeze(-1), f1, p1)
        y0 = torch.where(rnd, torch.rand(k, device=dev) * 2 * math.pi - math.pi, y0)
        y1 = torch.where(rnd, torch.rand(k, device=dev) * 2 * math.pi - math.pi, y1)
        # In the first lesson the learner starts roughly facing the target.
        to1 = p1 - p0
        face = torch.atan2(-to1[:, 0], -to1[:, 2]) + (torch.rand(k, device=dev) - 0.5) * 2.0
        y0 = torch.where(near, face, y0)
        P = torch.stack([p0, p1], 1).reshape(-1, 3)
        Y = torch.stack([y0, y1], 1).reshape(-1)
        rr = torch.stack([rnd, rnd], 1).reshape(-1)
        mt = torch.where(rr, torch.full_like(mt, 1.0 / self.c.thrust_to_weight), mt)
        cy, sy = torch.cos(Y), torch.sin(Y)
        zero, one = torch.zeros_like(cy), torch.ones_like(cy)
        Rm = torch.stack([torch.stack([cy, zero, sy], -1), torch.stack([zero, one, zero], -1), torch.stack([-sy, zero, cy], -1)], -2)
        s = self.s
        s["p"][both] = P
        s["v"][both] = 0.0
        s["R"][both] = Rm
        s["w"][both] = 0.0
        s["mt"][both] = mt
        s["cam"][both] = 0.0
        s["wash_t"][both] = 0.0
        s["thrust_scale"][both] = 1.0 + (torch.rand(2 * k, device=dev) * 2 - 1) * cfg.phys_noise
        s["drag_scale"][both] = 1.0 + (torch.rand(2 * k, 1, device=dev) * 2 - 1) * cfg.phys_noise
        hp = cfg.hp_range[0] + torch.rand(2 * k, device=dev) * (cfg.hp_range[1] - cfg.hp_range[0])
        hp = torch.where(torch.rand(2 * k, device=dev) < 0.4, torch.full_like(hp, 100.0), hp)
        self.max_hp[both] = hp
        self.hp[both] = hp
        self.cool[both] = 0.0
        self.bloom[both] = 0.0
        self.since_shot[both] = 9.0
        self.recent[both] = 0.0
        self.axes[both] = 0.0
        self.aim[both] = False
        self.fire[both] = False
        self.ground[both] = False
        self.last_act[both] = 0.0
        self.last_seen[both] = P.reshape(k, 2, 3).flip(1).reshape(-1, 3)      # everyone knows where the other pad is
        self.unseen_t[both] = 0.0
        if hidden.any():
            # Lost each other a while ago: the last sighting is stale and some metres off.
            hb = torch.stack([hidden, hidden], 1).reshape(-1)
            ls = self.last_seen[both] + (torch.rand(2 * k, 3, device=dev) * 2 - 1) * torch.tensor([7.0, 2.5, 7.0], device=dev)
            ls[:, 1] = ls[:, 1].clamp(0.5, 10.0)
            self.last_seen[both] = torch.where(hb.unsqueeze(-1), ls, self.last_seen[both])
            self.unseen_t[both] = torch.where(hb, 3.0 + 20.0 * torch.rand(2 * k, device=dev), self.unseen_t[both])
        self.plife[both] = 0.0
        self.time_left[idx] = cfg.round_time[0] + torch.rand(k, device=dev) * (cfg.round_time[1] - cfg.round_time[0])
        self.arm[idx] = torch.rand(k, device=dev) * 2 * math.pi
        self.ep_dealt[both] = 0.0
        self.ep_shots[both] = 0.0
        self.ep_hits[both] = 0.0
        self.ep_bumps[both] = 0.0
        self.ep_ground[both] = 0.0
        self.ep_len[idx] = 0.0
        self._fresh = both

    # ---------------------------------------------------------------------------------
    def action_to_sticks(self, act):
        """The six outputs -> the pad: four raw axes, the aim button, the trigger.
        forward / right / turn(left +) / up keep their meaning in both flight modes
        (in aim mode `up` tilts the gun instead of climbing)."""
        c = self.c
        a = act[:, :4].clamp(-1.0, 1.0)
        aim = act[:, 4] > 0.0
        fire = act[:, 5] > 0.0
        hov = c.hover_throttle
        thr = torch.where(a[:, 3] > 0, hov + a[:, 3] * (1.0 - hov), hov * (1.0 + a[:, 3]))
        sf = lambda x: F.stick_for(c, x)
        fly = torch.stack([-sf(thr), -sf(a[:, 2]), sf(-a[:, 0]), sf(a[:, 1])], -1)
        aimx = torch.stack([sf(-a[:, 0]), sf(a[:, 1]), sf(a[:, 3]), -sf(a[:, 2])], -1)
        return torch.where(aim.unsqueeze(-1), aimx, fly), aim, fire

    def step(self, act):
        """act (N, 6). Returns reward (N,), done (B,), info dict. Observations: call observe()."""
        cfg, c, s = self.cfg, self.c, self.s
        N, dev = self.N, self.dev
        self.axes, self.aim, self.fire = self.action_to_sticks(act)
        jerk = ((act[:, :4].clamp(-1, 1) - self.last_act[:, :4]) ** 2).sum(-1) + 0.25 * ((act[:, 4:] > 0).float() - self.last_act[:, 4:]).abs().sum(-1)
        self.last_act = torch.cat([act[:, :4].clamp(-1, 1), (act[:, 4:] > 0).float()], -1)
        dmg = torch.zeros(N, device=dev)       # damage TAKEN this step
        bump = torch.zeros(N, device=dev)
        grounded = torch.zeros(N, dtype=torch.bool, device=dev)
        for _ in range(cfg.act_every):
            self._fire_tick()
            dmg = dmg + self._pellet_tick()
            force = F.flight_step(c, s, self.axes, self.aim, self.ground)
            p_prev = s["p"].clone()
            F.integrate(c, s, force)
            bump = bump + self._collide(p_prev)
            grounded = grounded | self.ground
            self.cool = (self.cool - c.dt).clamp(min=0.0)
            self.since_shot = self.since_shot + c.dt
            self.bloom = torch.where(self.since_shot > 0.25, (self.bloom - c.gun_bloom_recovery_deg * c.dt).clamp(min=0.0), self.bloom)
            self.recent = (self.recent - 18.0 * c.dt).clamp(min=0.0)
            self.arm = torch.remainder(self.arm + self.geo.arm_rate * c.dt, 2 * math.pi)
        self.s["R"] = F.orthonormalize(s["R"])
        dt_step = cfg.act_every * c.dt
        self.time_left = self.time_left - dt_step
        self.ep_len += 1
        self.hp = self.hp - dmg
        self.recent = self.recent + dmg
        dealt = dmg[self.opp]
        self.ep_dealt += dealt
        self.ep_bumps += (bump > 0).float()
        # --- Reward: damage dealt minus taken, the round, and small costs for rough flying.
        rew = (dealt - dmg) / 100.0
        ko = self.hp <= 0.0
        ko_env = ko.view(-1, 2).any(-1)
        win = ko[self.opp].float() - ko.float()
        timeout = (self.time_left <= 0.0) & ~ko_env
        frac = self.hp / self.max_hp
        lead = torch.sign(frac - frac[self.opp])
        rew = rew + win + (cfg.clock_reward * lead - cfg.clock_penalty) * timeout.repeat_interleave(2)
        rew = rew - cfg.jerk_cost * jerk - cfg.bump_cost * bump.clamp(max=8.0) - cfg.ground_cost * grounded.float()
        self.ep_ground += grounded.float()
        done = ko_env | timeout
        info = {"win": win, "lead": lead, "timeout": timeout, "ko_env": ko_env, "bump": bump}
        return rew, done, info

    # ---------------------------------------------------------------------------------
    def _fire_tick(self):
        c, s, cfg = self.c, self.s, self.cfg
        go = self.fire & (self.cool <= 0.0)
        if not go.any():
            return
        N, dev = self.N, self.dev
        R = s["R"]
        a = c.cam_init_pitch + s["cam"]
        ca, sa = torch.cos(a).unsqueeze(-1), torch.sin(a).unsqueeze(-1)
        gz = R[:, :, 2] * ca - R[:, :, 1] * sa         # the gun basis' z (back) and y (up)
        gy = R[:, :, 1] * ca + R[:, :, 2] * sa
        gx = R[:, :, 0]
        d = -gz
        cone = torch.deg2rad(c.gun_spread_deg + self.bloom)
        ang = torch.rand(N, device=dev) * 2 * math.pi
        r = cone * torch.sqrt(torch.rand(N, device=dev))
        d = d + gx * (torch.cos(ang) * torch.tan(r)).unsqueeze(-1) + gy * (torch.sin(ang) * torch.tan(r)).unsqueeze(-1)
        d = d / d.norm(dim=-1, keepdim=True)
        speed = c.shoot_speed + (s["v"] * d).sum(-1).clamp(min=0.0)
        o = s["p"] + d * 0.3
        life = c.rules["pellet_life"]
        wall = self.geo.raycast(o, d, speed * life)
        slot = self.pi
        g = go.nonzero().squeeze(-1)
        sl = slot[g]
        self.pp[g, sl] = o[g]
        self.pv[g, sl] = (d * speed.unsqueeze(-1))[g]
        self.plife[g, sl] = life
        self.pwall[g, sl] = wall[g]
        self.pi[g] = (sl + 1) % cfg.pellets
        self.cool[g] = 1.0 / c.gun_rate_of_fire
        self.bloom[g] = (self.bloom[g] + c.gun_bloom_per_shot_deg).clamp(max=c.gun_bloom_max_deg)
        self.since_shot[g] = 0.0
        self.ep_shots[g] += 1
        # Recoil, as whoop.gd's _shoot().
        s["v"][g] = s["v"][g] - d[g] * (c.gun_recoil_impulse / c.mass)
        s["w"][g] = s["w"][g] + gx[g] * math.radians(c.gun_recoil_kick_deg)

    def _pellet_tick(self):
        """Moves every live pellet one tick; returns the damage each whoop takes (N,)."""
        c, cfg = self.c, self.cfg
        dt = c.dt
        live = self.plife > 0.0
        dmg = torch.zeros(self.N, device=self.dev)
        if not live.any():
            return dmg
        seg = self.pv * dt
        seg_len = seg.norm(dim=-1)
        tc = self.s["p"][self.opp].unsqueeze(1)               # the target's centre
        rel = tc - self.pp
        along = ((rel * seg).sum(-1) / (seg_len * seg_len).clamp(min=1e-6)).clamp(0.0, 1.0)
        closest = self.pp + seg * along.unsqueeze(-1)
        hit = live & (((closest - tc) ** 2).sum(-1) <= cfg.hit_radius ** 2) & (along * seg_len <= self.pwall)
        n_hit = hit.float().sum(-1)
        dmg_to_opp = n_hit * c.rules["pellet_damage"]
        dmg = dmg_to_opp[self.opp]
        self.ep_hits += n_hit
        self.pp = self.pp + seg
        self.pwall = self.pwall - seg_len
        self.plife = torch.where(hit | (self.pwall <= 0.0), torch.zeros_like(self.plife), self.plife - dt)
        return dmg

    def _collide(self, p_prev):
        """Sphere against the gym's boxes: push out, bounce, scrub, and knock the attitude.
        Returns the impact speed (N,). Deliberately harsher and noisier than the game's contacts."""
        s, g, cfg, c = self.s, self.geo, self.cfg, self.c
        r = cfg.body_radius
        p = s["p"]
        N = self.N

        def closest(pt):
            q = torch.einsum("kji,nkj->nki", g.bR, pt.unsqueeze(1) - g.bC.unsqueeze(0))
            cl = torch.maximum(torch.minimum(q, g.bH.unsqueeze(0)), -g.bH.unsqueeze(0))
            dl = q - cl
            return dl, dl.norm(dim=-1)
        dl, dist = closest(p)
        k = dist.argmin(-1)
        dmin = dist[self.ar, k]
        touching = dmin < r
        self.ground = torch.zeros_like(touching)
        imp = torch.zeros(N, device=self.dev)
        # The windmill arm.
        arm_ang = self.arm.repeat_interleave(2)
        ql = g._arm_local(p, arm_ang)
        cl = torch.maximum(torch.minimum(ql, g.arm_h), -g.arm_h)
        da = ql - cl
        dist_a = da.norm(dim=-1)
        arm_hit = dist_a < r
        if not (touching.any() or arm_hit.any()):
            return imp
        # Normal in world space. A centre already inside a box (fast and thin): use where it came from.
        dl_k = dl[self.ar, k]
        inside = dmin < 1e-5
        if inside.any():
            dlp, _ = closest(p_prev)
            dl_k = torch.where(inside.unsqueeze(-1), dlp[self.ar, k], dl_k)
        n_l = dl_k / dl_k.norm(dim=-1, keepdim=True).clamp(min=1e-6)
        n = torch.einsum("nij,nj->ni", g.bR[k], n_l)
        pen = torch.where(inside, torch.zeros_like(dmin), r - dmin)
        # Arm contact overrides when it is the one touching.
        n_arm = g._arm_unrot(da / dist_a.unsqueeze(-1).clamp(min=1e-6), arm_ang)
        use_arm = arm_hit & ~touching
        n = torch.where(use_arm.unsqueeze(-1), n_arm, n)
        pen = torch.where(use_arm, r - dist_a, pen)
        hit = touching | arm_hit
        bad = hit & (n.norm(dim=-1) < 0.5)          # no usable normal: put it back where it was
        n = torch.where(bad.unsqueeze(-1), torch.tensor([0.0, 1.0, 0.0], device=self.dev).expand(N, 3), n)
        newp = torch.where(inside.unsqueeze(-1) & touching.unsqueeze(-1), p_prev, p + n * pen.unsqueeze(-1))
        s["p"] = torch.where(hit.unsqueeze(-1), newp, p)
        v = s["v"]
        vn = (v * n).sum(-1)
        into = hit & (vn < 0.0)
        e = c.bounce * (0.5 + torch.rand(N, device=self.dev))            # 0.15 .. 0.45
        vt = v - n * vn.unsqueeze(-1)
        # Coulomb friction on the slide (the game's contact material has friction 0.8), randomised.
        mu = 0.3 + 0.5 * torch.rand(N, device=self.dev)
        vt_len = vt.norm(dim=-1).clamp(min=1e-6)
        scrub = (1.0 - mu * (1.0 + e) * (-vn).clamp(min=0.0) / vt_len).clamp(min=0.0).unsqueeze(-1)
        newv = vt * scrub - n * (vn * e).unsqueeze(-1)
        s["v"] = torch.where(into.unsqueeze(-1), newv, v)
        imp = torch.where(into, -vn, imp)
        hard = into & (imp > 0.8)
        # In the game a 5 to 9 m/s knock spins the frame at 25 to 35 rad/s before the rate loop catches it.
        knock = (torch.rand(N, 3, device=self.dev) * 2 - 1) * (imp * 5.0).clamp(max=35.0).unsqueeze(-1)
        s["w"] = torch.where(hard.unsqueeze(-1), s["w"] + knock, s["w"])
        self.ground = hit & (n[:, 1] > 0.5)
        out = torch.where(hard, imp, torch.zeros_like(imp))
        if cfg.slide_knock > 0.0:
            # The real frame is not a ball: dragged along a surface it catches and tumbles.
            slide = hit & (vt_len > 1.0)
            sk = (torch.rand(N, 3, device=self.dev) * 2 - 1) * (vt_len * cfg.slide_knock).clamp(max=15.0).unsqueeze(-1)
            s["w"] = torch.where(slide.unsqueeze(-1), s["w"] + sk, s["w"])
            out = torch.where(slide, torch.maximum(out, 0.5 * vt_len), out)
        return out

    # ---------------------------------------------------------------------------------
    def sense(self):
        """Line of sight and the range fan, for the current state."""
        s, g = self.s, self.geo
        p = s["p"]
        a, b = p[0::2], p[1::2]
        d = b - a
        dist = d.norm(dim=-1).clamp(min=1e-6)
        los = g.raycast(a, d / dist.unsqueeze(-1), dist, self.arm) >= dist - 1e-4
        self.los = los.repeat_interleave(2)
        _, Hm = self.heading()
        dirs = torch.einsum("nji,rj->nri", Hm, self.rays_local)      # world = Hm^T local (Hm rows are the frame axes)
        o = p.unsqueeze(1).expand(-1, N_RAYS, -1).reshape(-1, 3)
        t = g.raycast(o, dirs.reshape(-1, 3), RAY_RANGE, self.arm.repeat_interleave(2 * N_RAYS))
        self.rays = t.view(self.N, N_RAYS)
        seen = self.los
        self.last_seen = torch.where(seen.unsqueeze(-1), p[self.opp], self.last_seen)
        self.unseen_t = torch.where(seen, torch.zeros_like(self.unseen_t), self.unseen_t + self.cfg.act_every * self.c.dt)

    def build_obs(self):
        """The undelayed 66 features (see OBS_LAYOUT) and the critic's extras, from the current state."""
        c, s, cfg = self.c, self.s, self.cfg
        opp = self.opp
        yaw, Hm = self.heading()
        R = s["R"]
        hv = lambda v: torch.einsum("nij,nj->ni", Hm, v)
        p, v = s["p"], s["v"]
        vis = self.los.float().unsqueeze(-1)
        tgt = torch.where(self.los.unsqueeze(-1), p[opp], self.last_seen)
        rel = tgt - p
        dist = rel.norm(dim=-1, keepdim=True).clamp(min=1e-6)
        dirw = rel / dist
        a = c.cam_init_pitch + s["cam"]
        ca, sa = torch.cos(a).unsqueeze(-1), torch.sin(a).unsqueeze(-1)
        gz = R[:, :, 2] * ca - R[:, :, 1] * sa
        gy = R[:, :, 1] * ca + R[:, :, 2] * sa
        gx = R[:, :, 0]
        in_gun = torch.stack([(dirw * gx).sum(-1), (dirw * gy).sum(-1), (dirw * gz).sum(-1)], -1)
        ogun = -gz[opp]
        o = torch.cat([
            hv(v) / 10.0,
            R[:, 1, :],                                             # R^T * UP
            torch.einsum("nji,nj->ni", R, s["w"]) / 10.0,
            (p[:, 1:2] / 12.0),
            (self.hp / self.max_hp).unsqueeze(-1),
            (self.hp[opp] / self.max_hp[opp]).unsqueeze(-1),
            s["mt"].unsqueeze(-1),
            s["cam"].unsqueeze(-1),
            self.aim.float().unsqueeze(-1),
            (self.cool * c.gun_rate_of_fire).unsqueeze(-1),
            (self.bloom / c.gun_bloom_max_deg).unsqueeze(-1),
            (self.recent / 50.0).clamp(max=2.0).unsqueeze(-1),
            vis,
            hv(dirw),
            dist / 20.0,
            hv(v[opp]) / 10.0 * vis,
            in_gun,
            hv(ogun) * vis,
            -(ogun * dirw).sum(-1, keepdim=True) * vis,
            (self.unseen_t / 10.0).clamp(max=1.0).unsqueeze(-1),
            1.0 - self.rays / RAY_RANGE,
            (self.time_left.repeat_interleave(2) / 40.0).clamp(0.0, 1.0).unsqueeze(-1),
            p / torch.tensor([20.0, 12.0, 12.0], device=self.dev),
            torch.sin(yaw).unsqueeze(-1), torch.cos(yaw).unsqueeze(-1),
        ], -1)
        relt = p[opp] - p
        priv = torch.cat([hv(relt) / 20.0, hv(v[opp]) / 10.0, hv(ogun), (self.cool[opp] * c.gun_rate_of_fire).unsqueeze(-1),
                          self.aim[opp].float().unsqueeze(-1), self.los.float().unsqueeze(-1)], -1)
        return o, priv

    def observe(self):
        """Senses, then returns (actor obs (N,72), critic extras (N,12)) with the pilot's delay applied."""
        self.sense()
        o, priv = self.build_obs()
        if self.cfg.obs_noise > 0:
            o = o + torch.randn_like(o) * self.cfg.obs_noise * self._noise_mask()
        self.obs_buf = torch.roll(self.obs_buf, 1, 0)
        self.obs_buf[0] = o
        if self._fresh is not None and self._fresh.numel() > 0:
            self.obs_buf[:, self._fresh] = o[self._fresh].unsqueeze(0)      # a new episode: no stale view
            self._fresh = None
        delayed = self.obs_buf[self.cfg.obs_delay]
        return torch.cat([delayed, self.last_act], -1), torch.cat([o, priv], -1)

    def _noise_mask(self):
        if not hasattr(self, "_nm"):
            m = torch.ones(OBS_DELAYED, device=self.dev)
            for i in (10, 11, 14, 15, 16, 17, 18, 33, 60):      # flags, counters and hit points are read exactly
                m[i] = 0.0
            self._nm = m
        return self._nm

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
OBS_DELAYED = 142          # everything the pilot sees, `obs_delay` policy steps late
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
 66..68 opponent velocity when last seen, heading frame / 10 (kept while it is out of sight)
 69..71 direction the last hit came from, heading frame (0 if not hit this round)
 72     seconds since that hit / 10 (capped at 1; 1 if never)
 73     opponent holding aim mode (0 when not in sight)
 74     opponent fired in the last 0.3 s (0 when not in sight)
 75     seconds since the round started / 20 (capped at 1)
 76..91 search memory: for 16 points spread through the venue (geo.search_points in the export; the game
        computes the same list), seconds since the pilot last had a clear line to each / 20 (capped at 1)
 92..93 two random numbers in -1..1 drawn at the launch and held for the round
 94..104  the nearest live pickup: direction in the heading frame (3), distance / 20 (1 if none), and what it
        is, one of seven: repair, rapid, triple, shield, turbo, mini, emp
 105..115 the second nearest, the same way
 116..120 own pickups in effect: rapid, triple, turbo, mini (share of their time left), shield (hits left / max)
 121..124 the opponent's, while in sight (0/1): shield, rapid or triple, turbo, mini
 125    own gun heat / the venue's limit (0 where guns do not heat)
 126    own gun overheated (0/1)
 127    opponent's gun overheated, while in sight
 128    own whoop scrambled by an EMP (0/1)
 129    the opponent scrambled, while in sight
 130..132 the way to fly to reach the opponent (or where it was last seen) by the venue's shortest route:
        the direction of the route's next point, heading frame
 133    that route's length / 40
 134..137 the same for the nearest live pickup (zeros and 1 if none)
 138..141 and for the second nearest
 142..147 the last action (forward, right, turn, up, aim, fire), not delayed
Positions (9, 61..63) are divided by the venue's half extents (x, height, z).
(The gym's three generations of network read the layout of the commit before this one: 72 / 96 / 116 inputs.
This simulator now trains the 136-input venue layout only.)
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
            if not boxes:
                return torch.zeros(0, 3, device=dev), torch.zeros(0, 3, device=dev), torch.zeros(0, 3, 3, device=dev)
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
        if g["hazard_boxes"]:
            self.hub = t(g["hazard_hub"])
            self.arm_h = t(g["hazard_boxes"][0]["size"]) * 0.5
        else:                                   # no windmill in this venue: park one where nothing can reach it
            self.hub = t([0.0, -500.0, 0.0])
            self.arm_h = t([0.1, 0.1, 0.1])
        self.arm_rate = float(g["hazard_rate"])
        self.spots = t(g["pickup_spots"][:16])
        self.n_spots = self.spots.shape[0]
        self.search = t(g["search_points"])
        self.half_t = t(g["half"])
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
        if self.oC.shape[0] == 0:
            return self._arm_ray(o, d, best, arm_ang)
        ol = torch.einsum("kji,mkj->mki", self.oR, o.unsqueeze(1) - self.oC.unsqueeze(0))
        dl = torch.einsum("kji,mj->mki", self.oR, d)
        dl = torch.where(dl.abs() < 1e-8, torch.full_like(dl, 1e-8), dl)
        t1 = (-self.oH.unsqueeze(0) - ol) / dl
        t2 = (self.oH.unsqueeze(0) - ol) / dl
        tmin = torch.minimum(t1, t2).amax(-1)
        tmax = torch.maximum(t1, t2).amin(-1)
        hit = (tmin <= tmax) & (tmin >= 0.0)
        best = torch.minimum(best, torch.where(hit, tmin, torch.full_like(tmin, 1e9)).amin(-1))
        return self._arm_ray(o, d, best, arm_ang)

    def _arm_ray(self, o, d, best, arm_ang):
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
        self.round_time = (50.0, 110.0)   # seconds on the clock at the start of an episode
        self.body_radius = 0.085      # the frame is 12 x 7 cm; a ball this size is a little fatter than it everywhere
        self.hold_max = 1.2           # a whoop may be held on its start for up to this long (half of them are not held)
        self.hit_radius = 0.67        # WHOOP_RADIUS + PELLET_HIT_PAD
        self.pellets = 24             # rapid fire doubles what can be in the air
        self.start_fx = 0.15          # with pickups on: chance a whoop starts the round already holding one
        self.start_hurt = 0.15        # ... and chance it starts already hurt (a repair kit is then worth the trip)
        self.nav_cache = ""           # directory to keep the venue's route table in (it takes seconds to build)
        self.pickups = 1.0            # share of rounds with the venue's pickups in play
        self.jerk_cost = 0.004        # per unit of squared stick change per step
        self.bump_cost = 0.05         # per m/s of impact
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
        self.last_seen_v = z(N, 3)
        self.hit_dir = z(N, 3)
        self.hit_t = torch.full((N,), 99.0, device=dev)
        self.round_t = z(B)
        self.zlat = z(N, 2)
        self.hold = z(N)
        self.ep_knocks = z(N)
        # Pickups (features/dogfight/pickups.gd). Kinds: 0 repair, 1 rapid, 2 triple, 3 shield, 4 turbo, 5 mini,
        # 6 other (seekers, bouncy balls, EMP: in the game, not modelled here; taking one does nothing).
        nS = self.geo.n_spots
        self.pk_on = torch.zeros(B, nS, dtype=torch.bool, device=dev)
        self.pk_live = torch.zeros(B, nS, dtype=torch.bool, device=dev)
        self.pk_kind = torch.zeros(B, nS, dtype=torch.long, device=dev)
        self.pk_t = z(B, nS)
        # The venue's rules (arena_data.gd VENUES, as exported).
        vr = c.raw.get("venue_rules", {})
        self.vr = vr
        self.dmg = float(vr.get("pellet_damage", c.rules["pellet_damage"]))
        self.ball_speed = float(vr.get("pellet_speed", 0.0))
        self.ball_g = float(vr.get("pellet_gravity", 0.0))
        self.ball_life = float(vr.get("pellet_life", c.rules["pellet_life"]))
        self.heat_max = float(vr.get("heat_max", 0.0))
        self.heat_cool = float(vr.get("heat_cool", 0.0))
        self.heat_delay = float(vr.get("heat_delay", 0.0))
        self.heat_resume = float(vr.get("heat_resume", 0.0))
        self.rapid_cools = bool(vr.get("rapid_cools", False))
        self.shield_hits = float(vr.get("shield_hits", c.rules["shield_hits"]))
        self.repair_hp = float(vr.get("repair_hp", c.rules["repair_hp"]))
        self.respawn = float(vr.get("respawn", c.rules["pickup_respawn"]))
        names = ["repair", "rapid", "triple", "shield", "turbo", "mini", "emp"]
        have = vr.get("pickups", names)
        w = [1.0 if nm in have else 0.0 for nm in names]
        self.emp_on = "seeker" not in have and "emp" in have      # (in the gym kind 6 stands for the three unmodelled ones)
        if not self.emp_on:
            w[6] = 1.0 if any(nm in have for nm in ("emp", "seeker", "bouncy")) else 0.0
        self.kind_w = torch.tensor(w, device=dev)
        self.heat = z(N)
        self.overheated = torch.zeros(N, dtype=torch.bool, device=dev)
        self.stun = z(N)
        self.ep_hot = z(N)            # decisions spent overheated
        self.search_t = torch.full((N, 16), 99.0, device=dev)
        self.fx = z(N, 4)             # seconds left: rapid, triple, turbo, mini
        self.shield = z(N)            # hits the bubble still soaks
        self.shield_t = z(N)
        self.base_thrust = torch.ones(N, device=dev)
        self.base_drag = torch.ones(N, 1, device=dev)
        self.pmult = torch.ones(N, cfg.pellets, device=dev)
        self.pdist = z(N, cfg.pellets)
        ft = c.rules["fx_time"]
        self.fx_time = torch.tensor([ft["rapid"], ft["triple"], ft["turbo"], ft["mini"]], device=dev)
        self.ep_pickups = z(N)
        from navfield import NavField
        self.nav = NavField(self.geo, c.geo, dev, cfg.nav_cache)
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
        # Pads: half the time not the tidy "facing the middle" heading.
        y0 = torch.where(~rnd & (torch.rand(k, device=dev) < 0.5), torch.rand(k, device=dev) * 2 * math.pi - math.pi, y0)
        y1 = torch.where(~rnd & (torch.rand(k, device=dev) < 0.5), torch.rand(k, device=dev) * 2 * math.pi - math.pi, y1)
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
        self.base_thrust[both] = 1.0 + (torch.rand(2 * k, device=dev) * 2 - 1) * cfg.phys_noise
        self.base_drag[both] = 1.0 + (torch.rand(2 * k, 1, device=dev) * 2 - 1) * cfg.phys_noise
        s["thrust_scale"][both] = self.base_thrust[both]
        s["drag_scale"][both] = self.base_drag[both]
        self.fx[both] = 0.0
        self.shield[both] = 0.0
        self.shield_t[both] = 0.0
        self.ep_pickups[both] = 0.0
        u2 = torch.rand(k, device=dev)
        nS = self.geo.n_spots
        on = (u2 < cfg.pickups).unsqueeze(-1).expand(-1, nS).clone()
        self.pk_on[idx] = on
        self.pk_live[idx] = on
        self.pk_kind[idx] = torch.multinomial(self.kind_w, k * nS, replacement=True).view(k, nS)
        self.pk_t[idx] = 0.0
        # Mid-fight situations: someone already holds a pickup, someone is already hurt.
        if cfg.start_fx > 0:
            lucky = (torch.rand(2 * k, device=dev) < cfg.start_fx) & on[:, 0].repeat_interleave(2)
            what = torch.randint(0, 5, (2 * k,), device=dev)
            fx0 = torch.zeros(2 * k, 4, device=dev)
            for col in range(4):
                fx0[:, col] = torch.where(lucky & (what == col), self.fx_time[col] * (0.4 + 0.6 * torch.rand(2 * k, device=dev)), fx0[:, col])
            self.fx[both] = fx0
            shl = lucky & (what == 4)
            self.shield[both] = torch.where(shl, torch.rand(2 * k, device=dev) * self.shield_hits, torch.zeros(2 * k, device=dev)).ceil()
            self.shield_t[both] = torch.where(shl, torch.full((2 * k,), 20.0, device=dev), torch.zeros(2 * k, device=dev))
            hurt = torch.rand(2 * k, device=dev) < cfg.start_hurt
            self.hp[both] = torch.where(hurt, self.hp[both] * (0.3 + 0.5 * torch.rand(2 * k, device=dev)), self.hp[both])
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
        self.ep_knocks[both] = 0.0
        self.last_seen_v[both] = 0.0
        self.hit_dir[both] = 0.0
        self.hit_t[both] = 99.0
        self.round_t[idx] = 0.0
        self.search_t[both] = 99.0
        self.heat[both] = 0.0
        self.overheated[both] = False
        self.stun[both] = 0.0
        self.ep_hot[both] = 0.0
        self.zlat[both] = torch.rand(2 * k, 2, device=dev) * 2 - 1
        self.hold[both] = torch.where((torch.rand(2 * k, device=dev) < 0.5) & ~rr, torch.rand(2 * k, device=dev) * cfg.hold_max, torch.zeros(2 * k, device=dev))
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
        held = self.hold > 0.0
        self.fire = self.fire & ~held
        keep = {k_: s[k_].clone() for k_ in ("p", "v", "R", "w", "mt")} if held.any() else None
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
            v_before = s["v"].clone()
            bump = bump + self._collide(p_prev)
            self._bump_whoops()
            self.ep_knocks += ((s["v"] - v_before).norm(dim=-1) > 2.2).float()       # what the game's harness counts as a knock
            grounded = grounded | self.ground
            self.cool = (self.cool - c.dt).clamp(min=0.0)
            self.since_shot = self.since_shot + c.dt
            self.bloom = torch.where(self.since_shot > 0.25, (self.bloom - c.gun_bloom_recovery_deg * c.dt).clamp(min=0.0), self.bloom)
            self.recent = (self.recent - 18.0 * c.dt).clamp(min=0.0)
            if self.heat_max > 0.0:
                self.heat = torch.where(self.since_shot > self.heat_delay, (self.heat - self.heat_cool * c.dt).clamp(min=0.0), self.heat)
                self.overheated = self.overheated & (self.heat > self.heat_resume)
            # Scrambled by an EMP: the gyro twitches (as fighter / whoop do it in the game).
            st = self.stun > 0.0
            if st.any():
                tw = (torch.rand(N, 3, device=dev) * 2 - 1) * torch.tensor([14.0, 7.0, 14.0], device=dev) * c.dt
                s["w"] = torch.where(st.unsqueeze(-1), s["w"] + tw, s["w"])
            self.stun = (self.stun - c.dt).clamp(min=0.0)
            self.arm = torch.remainder(self.arm + self.geo.arm_rate * c.dt, 2 * math.pi)
        self.s["R"] = F.orthonormalize(s["R"])
        dt_step = cfg.act_every * c.dt
        if keep is not None:
            for k_, val in keep.items():
                s[k_] = torch.where(held.view(-1, *([1] * (val.dim() - 1))), val, s[k_])
        self.hold = (self.hold - dt_step).clamp(min=0.0)
        self._pickups(dt_step, held)
        self.round_t = self.round_t + dt_step
        self.time_left = self.time_left - dt_step
        self.ep_len += 1
        self.hp = self.hp - dmg
        self.recent = self.recent + dmg
        got = dmg > 0.0
        hd = s["p"][self.opp] - s["p"]
        self.hit_dir = torch.where(got.unsqueeze(-1), hd / hd.norm(dim=-1, keepdim=True).clamp(min=1e-6), self.hit_dir)
        self.hit_t = torch.where(got, torch.zeros_like(self.hit_t), self.hit_t + dt_step)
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
        self.ep_hot += self.overheated.float()
        done = ko_env | timeout
        info = {"win": win, "lead": lead, "timeout": timeout, "ko_env": ko_env, "bump": bump}
        return rew, done, info

    # ---------------------------------------------------------------------------------
    def _fire_tick(self):
        c, s, cfg = self.c, self.s, self.cfg
        go = self.fire & (self.cool <= 0.0) & ~self.overheated & (self.stun <= 0.0)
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
        speed = (self.ball_speed if self.ball_speed > 0 else c.shoot_speed) + (s["v"] * d).sum(-1).clamp(min=0.0)
        o = s["p"] + d * 0.3
        life = self.ball_life
        v0 = d * speed.unsqueeze(-1)
        if self.ball_g > 0.0:
            # An arcing ball: where it meets the venue, by eight straight chords along its flight.
            wall = torch.full((N,), life, device=dev)
            K = 8
            hgt = torch.tensor([0.0, 1.0, 0.0], device=dev)
            pos = lambda tt: o + v0 * tt - hgt * (0.5 * self.ball_g * tt * tt)
            for kk in range(K):
                t0_, t1_ = life * kk / K, life * (kk + 1) / K
                a_, b_ = pos(t0_), pos(t1_)
                dv = b_ - a_
                ln = dv.norm(dim=-1).clamp(min=1e-6)
                hd = self.geo.raycast(a_, dv / ln.unsqueeze(-1), ln)
                th = t0_ + (hd / ln) * (t1_ - t0_)
                wall = torch.where((hd < ln - 1e-4) & (wall >= life), th, wall)
        else:
            wall = self.geo.raycast(o, d, speed * life) / speed          # seconds until it meets the venue
        slot = self.pi
        g = go.nonzero().squeeze(-1)
        sl = slot[g]
        self.pp[g, sl] = o[g]
        self.pv[g, sl] = v0[g]
        self.pmult[g, sl] = torch.where(self.fx[g, 1] > 0, 3.0, 1.0)
        self.pdist[g, sl] = 0.0
        self.plife[g, sl] = life
        self.pwall[g, sl] = wall[g]
        self.pi[g] = (sl + 1) % cfg.pellets
        self.cool[g] = 1.0 / c.gun_rate_of_fire / torch.where(self.fx[g, 0] > 0, 2.0, 1.0)
        self.bloom[g] = (self.bloom[g] + c.gun_bloom_per_shot_deg).clamp(max=c.gun_bloom_max_deg)
        self.since_shot[g] = 0.0
        self.ep_shots[g] += 1
        if self.heat_max > 0.0:
            # One trigger pull, one unit of heat (not while RAPID FIRE cools the gun, where the venue says so).
            hot = go & ~((self.fx[:, 0] > 0) & self.rapid_cools)
            self.heat = torch.where(hot, self.heat + 1.0, self.heat)
            self.overheated = self.overheated | (self.heat >= self.heat_max)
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
        if self.ball_g > 0.0:
            self.pv[..., 1] = self.pv[..., 1] - self.ball_g * dt          # gravity first, then the move (as pellets.gd)
        seg = self.pv * dt
        seg_len = seg.norm(dim=-1)
        tc = self.s["p"][self.opp].unsqueeze(1)               # the target's centre
        rel = tc - self.pp
        along = ((rel * seg).sum(-1) / (seg_len * seg_len).clamp(min=1e-6)).clamp(0.0, 1.0)
        closest = self.pp + seg * along.unsqueeze(-1)
        # (Mini mode halves the whoop, not the pellet's pad.)
        rad = torch.where(self.fx[self.opp, 3] > 0, cfg.hit_radius - 0.5 * c.rules["whoop_radius"], cfg.hit_radius).unsqueeze(-1)
        hit = live & (((closest - tc) ** 2).sum(-1) <= rad ** 2) & (along * dt <= self.pwall)
        # Triple shot: the two side pellets fan out 6 degrees, so they only count up close.
        n_hit = (hit.float() * torch.where((self.pmult > 1.5) & (self.pdist < 6.0), 3.0, 1.0)).sum(-1)
        self.ep_hits += n_hit
        sh = self.shield[self.opp]
        soaked = torch.minimum(sh, n_hit)
        self.shield[self.opp] = sh - soaked
        dmg_to_opp = (n_hit - soaked) * self.dmg
        dmg = dmg_to_opp[self.opp]
        self.pdist = self.pdist + seg_len
        self.pp = self.pp + seg
        self.pwall = self.pwall - dt
        self.plife = torch.where(hit | (self.pwall <= 0.0), torch.zeros_like(self.plife), self.plife - dt)
        return dmg

    def _pickups(self, dt_step, held):
        """Fly through a live pickup to take it; the spot refills with something else 15 s later."""
        c, s = self.c, self.s
        B, dev = self.B, self.dev
        r = c.rules
        self.fx = (self.fx - dt_step).clamp(min=0.0)
        self.shield_t = (self.shield_t - dt_step).clamp(min=0.0)
        self.shield = torch.where(self.shield_t > 0, self.shield, torch.zeros_like(self.shield))
        nS = self.geo.n_spots
        d = (s["p"].view(B, 2, 1, 3) - self.geo.spots.view(1, 1, nS, 3)).norm(dim=-1)          # (B, 2, nS)
        can = (d < r["pickup_grab"]) & self.pk_live.unsqueeze(1) & ~held.view(B, 2, 1)
        can[:, 1] = can[:, 1] & ~can[:, 0]                 # both at once: whoop 0 has it
        if can.any():
            kind = self.pk_kind.unsqueeze(1).expand(-1, 2, -1)
            got = lambda kk: (can & (kind == kk)).any(-1).reshape(-1)
            g0 = got(0)
            self.hp = torch.where(g0, torch.minimum(self.max_hp, self.hp + self.repair_hp), self.hp)
            if self.emp_on:
                g6 = got(6)
                near = (s["p"] - s["p"][self.opp]).norm(dim=-1) < 9.0
                self.stun = torch.where((g6[self.opp]) & near, torch.full_like(self.stun, 1.8), self.stun)
            for col, kk in ((0, 1), (1, 2), (2, 4), (3, 5)):
                self.fx[:, col] = torch.where(got(kk), self.fx_time[col], self.fx[:, col])
            g3 = got(3)
            self.shield = torch.where(g3, torch.full_like(self.shield, self.shield_hits), self.shield)
            self.shield_t = torch.where(g3, torch.full_like(self.shield_t, r["fx_time"]["shield"]), self.shield_t)
            self.ep_pickups += can.any(-1).reshape(-1).float()
            taken = can.any(1)
            self.pk_live = self.pk_live & ~taken
            self.pk_t = torch.where(taken, torch.full_like(self.pk_t, self.respawn), self.pk_t)
        self.pk_t = (self.pk_t - dt_step).clamp(min=0.0)
        back = self.pk_on & ~self.pk_live & (self.pk_t <= 0.0)
        if back.any():
            self.pk_live = self.pk_live | back
            self.pk_kind = torch.where(back, torch.multinomial(self.kind_w, B * nS, replacement=True).view(B, nS), self.pk_kind)
        turbo = self.fx[:, 2] > 0
        s["thrust_scale"] = self.base_thrust * torch.where(turbo, r["turbo_thrust"], 1.0)
        s["drag_scale"] = self.base_drag * torch.where(turbo, r["turbo_drag"], 1.0).unsqueeze(-1)

    def _bump_whoops(self):
        """Two whoops that touch push apart and trade the speed along the line between them."""
        s = self.s
        d = s["p"] - s["p"][self.opp]
        dist = d.norm(dim=-1)
        hit = dist < 2.0 * self.cfg.body_radius
        if not hit.any():
            return
        n = d / dist.unsqueeze(-1).clamp(min=1e-6)
        s["p"] = torch.where(hit.unsqueeze(-1), s["p"] + n * (self.cfg.body_radius - 0.5 * dist).unsqueeze(-1), s["p"])
        vn = (s["v"] * n).sum(-1)
        vo = (s["v"][self.opp] * n).sum(-1)
        closing = hit & (vn - vo < 0.0)
        s["v"] = torch.where(closing.unsqueeze(-1), s["v"] + n * ((vo - vn) * 0.65).unsqueeze(-1), s["v"])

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
        self.last_seen_v = torch.where(seen.unsqueeze(-1), s["v"][self.opp], self.last_seen_v)
        # Search memory: which of the venue's search points are in plain view from here.
        K = g.search.shape[0]
        o2 = p.unsqueeze(1).expand(-1, K, -1).reshape(-1, 3)
        dv = g.search.unsqueeze(0).expand(self.N, -1, -1).reshape(-1, 3) - o2
        dn = dv.norm(dim=-1).clamp(min=1e-6)
        clear = (g.raycast(o2, dv / dn.unsqueeze(-1), dn, self.arm.repeat_interleave(2 * K)) >= dn - 1e-4).view(self.N, K)
        self.search_t = torch.where(clear, torch.zeros_like(self.search_t), self.search_t + self.cfg.act_every * self.c.dt)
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
            (p[:, 1:2] / self.geo.half_t[1]),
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
            p / self.geo.half_t,
            torch.sin(yaw).unsqueeze(-1), torch.cos(yaw).unsqueeze(-1),
            hv(self.last_seen_v) / 10.0,
            hv(self.hit_dir),
            (self.hit_t / 10.0).clamp(max=1.0).unsqueeze(-1),
            self.aim[opp].float().unsqueeze(-1) * vis,
            (self.since_shot[opp] < 0.3).float().unsqueeze(-1) * vis,
            (self.round_t.repeat_interleave(2) / 20.0).clamp(max=1.0).unsqueeze(-1),
            (self.search_t / 20.0).clamp(max=1.0),
            self.zlat,
            self._pickup_obs(hv, vis),
            (self.heat / max(self.heat_max, 1.0)).unsqueeze(-1),
            self.overheated.float().unsqueeze(-1),
            self.overheated[opp].float().unsqueeze(-1) * vis,
            (self.stun > 0).float().unsqueeze(-1),
            (self.stun[opp] > 0).float().unsqueeze(-1) * vis,
            self._route_obs(hv, tgt),
        ], -1)
        relt = p[opp] - p
        priv = torch.cat([hv(relt) / 20.0, hv(v[opp]) / 10.0, hv(ogun), (self.cool[opp] * c.gun_rate_of_fire).unsqueeze(-1),
                          self.aim[opp].float().unsqueeze(-1), self.los.float().unsqueeze(-1)], -1)
        return o, priv

    def _route_obs(self, hv, tgt):
        """Which way to the opponent's (last known) place and to the two nearest pickups, along the venue's routes."""
        p = self.s["p"]
        d0, l0 = self.nav.route(p, tgt)
        out = [hv(d0), (l0 / 40.0).unsqueeze(-1)]
        for q in range(2):
            has = self._pk_has[q]
            dq, lq = self.nav.route(p, self._pk_pos[q])
            out += [hv(dq) * has.unsqueeze(-1), torch.where(has, lq / 40.0, torch.ones_like(lq)).unsqueeze(-1)]
        return torch.cat(out, -1)

    def _pickup_obs(self, hv, vis):
        B, N = self.B, self.N
        nS = self.geo.n_spots
        p = self.s["p"]
        rel = self.geo.spots.view(1, 1, nS, 3) - p.view(B, 2, 1, 3)
        d = rel.norm(dim=-1)
        d = torch.where(self.pk_live.unsqueeze(1), d, torch.full_like(d, 1e6))
        d2, j2 = torch.topk(d, 2, dim=-1, largest=False)                      # (B, 2, 2): the two nearest
        parts = []
        self._pk_pos, self._pk_has = [], []
        for q in range(2):
            dmin, j = d2[..., q], j2[..., q]
            has = (dmin < 1e5).reshape(-1)
            relj = torch.gather(rel, 2, j.view(B, 2, 1, 1).expand(-1, -1, 1, 3)).reshape(N, 3)
            dist = dmin.reshape(-1).clamp(min=1e-6)
            dirw = relj / dist.unsqueeze(-1)
            self._pk_pos.append(p + relj)
            self._pk_has.append(has)
            kind = torch.gather(self.pk_kind, 1, j).reshape(-1)
            onehot = torch.nn.functional.one_hot(kind, 7).float() * has.unsqueeze(-1)
            parts += [hv(dirw) * has.unsqueeze(-1), torch.where(has, dist / 20.0, torch.ones_like(dist)).unsqueeze(-1), onehot]
        opp = self.opp
        mine = torch.cat([self.fx / self.fx_time, (self.shield / self.shield_hits).unsqueeze(-1)], -1)
        theirs = torch.stack([(self.shield[opp] > 0).float(), ((self.fx[opp, 0] > 0) | (self.fx[opp, 1] > 0)).float(), (self.fx[opp, 2] > 0).float(), (self.fx[opp, 3] > 0).float()], -1) * vis
        return torch.cat(parts + [mine, theirs], -1)

    def observe(self):
        """Senses, then returns (actor obs (N,148), critic input (N,154)) with the pilot's delay applied."""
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
            for i in (10, 11, 14, 15, 16, 17, 18, 33, 60, 72, 73, 74, 75) + tuple(range(76, 94)) + tuple(range(98, 105)) + tuple(range(109, 130)):      # flags, counters and hit points are read exactly
                m[i] = 0.0
            self._nm = m
        return self._nm

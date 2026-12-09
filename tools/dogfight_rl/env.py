"""A batched, GPU dogfight: thousands of 1v1 duels at once, each in its own arena under its own rules.

Whoops fly flight.py (the game's flight model, validated against the real
airframe), collide with their arena's boxes (a real venue exported from the game,
or a procedural one from procgen.py), and shoot rounds under that duel's rules
(speed, drop, damage, rate of fire, heat), with the game's spread and bloom.
One episode is one round: until a knockout or the clock runs out.

Indexing: N = 2 * B whoops; whoop n belongs to duel n // 2 and its opponent is n ^ 1.
The policy acts every `act_every` physics ticks (60 Hz) and its last action is held.

The observation layout here is THE specification; features/dogfight/net_pilot.gd
builds the same vector in the game (see OBS_LAYOUT and the parity test).
"""
import math
import torch
import flight as F
from consts import Consts, venue_json

# ---- Observation layout (index ranges into the vector) --------------------------------
OBS_DELAYED = 162          # everything the pilot sees, `obs_delay` policy steps late
ACT_DIM = 6               # forward, right, turn, up (or gimbal in aim mode), aim button, fire
OBS_DIM = OBS_DELAYED + ACT_DIM     # the last action is appended fresh (a pilot knows their own hands)
N_RAYS = 42
RAY_RANGE = 40.0
RAY_LOG = math.log1p(RAY_RANGE / 0.5)
PRIV_DIM = 12             # extra inputs for the critic only (true state of the opponent)
N_RULES = 14
HEAR_RANGE = 50.0
OBS_LAYOUT = """
The GENERAL layout (168 inputs): nothing in it is tied to a venue. No position, no heading, no height;
every direction is in the pilot's own heading frame (right, up, back) or gun frame.
ld(d) = min(log(1 + d / 4) / 3, 1.5) scales a distance in metres (4 m: 0.23, 20 m: 0.60, 80 m: 1.0).
 0..2   own velocity in the heading frame / 10
 3..5   world up in the body frame
 6..8   angular velocity in the body frame / 10
 9      own hit points / max
 10     opponent hit points / max
 11     motor thrust (-1..1)
 12     gun gimbal (cam_pitch_add, rad)
 13     aim mode held (0/1)
 14     gun cooldown (0..1 of the time between rounds)
 15     gun bloom (0..1)
 16     hit points lost recently (decays 18/s) / 50
 17     own gun heat / the limit (0 where guns do not heat)
 18     own gun overheated (0/1)
 19     own whoop scrambled by an EMP (0/1)
 20     opponent in line of sight (0/1)
 21..23 direction to the opponent (or to where it was last seen)
 24     ld(distance to that)
 25..27 opponent velocity / 10 (0 when not in sight)
 28..30 that direction in the gun's frame (right, up, back): the crosshair is (0, 0, -1)
 31..33 the firing solution in the gun's frame: where the gun must point for a round to arrive, given the
        round's speed and drop (the rules below) and the target's velocity (zero when not in sight)
 34     that round's time of flight / 2 s (capped at 1)
 35..37 opponent's gun direction (0 when not in sight)
 38     how squarely the opponent's gun is on us, -1..1 (0 when not in sight)
 39     seconds since the opponent was in sight / 10 (capped at 1)
 40..42 opponent velocity when last seen / 10 (kept while it is out of sight)
 43..45 direction the last hit came from (0 if not hit this round)
 46     seconds since that hit / 10 (capped at 1; 1 if never)
 47     opponent holding aim mode (0 when not in sight)
 48     opponent fired in the last 0.3 s (0 when not in sight)
 49     opponent's gun overheated (0 when not in sight)
 50     opponent scrambled (0 when not in sight)
 51     seconds since the round started / 20 (capped at 1)
 52     time left / 40 (capped at 1; 1 where there is no clock)
 53..54 two random numbers in -1..1 drawn at the launch and held for the round
 55..57 hearing: the direction the opponent's motors are heard from, through walls (the true position plus
        an error that wanders and grows with distance: 0.5 m + 8 % of it)
 58     ld(distance heard)
 59     hearing valid (0: this pilot is deaf, or the opponent is beyond 50 m; then 55..58 are 0)
 60..101 42 range rays in the heading frame, 1 - log(1 + d / 0.5) / log(81), 0 beyond 40 m
        (16 level every 22.5 deg from dead ahead clockwise; 8 at +35 deg every 45; 8 at -35 deg offset 22.5;
        4 at +65 deg offset 45; 4 at -65 deg; straight up; straight down)
 102..112 the nearest live pickup: direction (3), ld(distance) (1 if none), and what it is, one of seven:
        repair, rapid, triple, shield, turbo, mini, emp / other
 113..123 the second nearest, the same way
 124..128 own pickups in effect: rapid, triple, turbo, mini (share of their time left; triple: of its 20 pulls), shield (hits left / max)
 129..132 the opponent's, while in sight (0/1): shield, rapid or triple, turbo, mini
 133..137 route hint to the opponent (to where it is heard, else to where it was last seen), by the space's
        route graph if it has one: direction of the route's next point (3), ld(route length), valid (0/1).
        Not given while the opponent is in sight, for a moment after it is lost, or where there is no graph.
 138..142 route hint to the nearest live pickup, 143..147 to the second nearest
 148..161 the rules of this fight: round speed / 100, round gravity / 10, round range (speed x life) / 100,
        damage per hit / own max hit points, damage per hit / opponent's max, seconds between rounds x 6,
        heat limit / 20 (0: guns do not heat), cooling per second / 10, seconds before cooling starts,
        heat at which an overheated gun fires again / 20, rapid fire stops heat (0/1), shield hits / 10,
        repair / own max hit points, pickup respawn / 30 s
 162..167 the last action (forward, right, turn, up, aim, fire), not delayed
(The gym's three generations of network read 72 / 96 / 116 inputs and the manor specialist 148: those layouts
are net_pilot.gd's `_observe()` / `_observe_venue()` and the simulator of the commits before this one.)
"""


def ld(d):
    return (torch.log1p(d / 4.0) / 3.0).clamp(max=1.5)


def ray_dirs():
    """The 42 ray directions in the heading frame (x right, y up, -z forward)."""
    out = []
    for n, el_deg, off in ((16, 0.0, 0.0), (8, 35.0, 0.0), (8, -35.0, 22.5), (4, 65.0, 45.0), (4, -65.0, 0.0)):
        el = math.radians(el_deg)
        for i in range(n):
            az = math.radians(360.0 / n * i + off)
            out.append((math.sin(az) * math.cos(el), math.sin(el), -math.cos(az) * math.cos(el)))
    out.append((0.0, 1.0, 0.0))
    out.append((0.0, -1.0, 0.0))
    return out


RAY_UP, RAY_DOWN, RAYS_LEVEL = 40, 41, 16
K_PROC, N_PROC, T_PAD = 112, 768, 16
FAR = -1000.0


def _slab(o, d, lo, hi):
    """Ray o + t d against axis-aligned boxes; shapes broadcast as (..., M, 1, 3) against (..., 1, K, 3).
    Returns the nearest entry distance over the boxes (..., M), 1e9 where none is hit."""
    inv = 1.0 / d
    t1 = (lo - o) * inv
    t2 = (hi - o) * inv
    tmin = torch.minimum(t1, t2).amax(-1)
    tmax = torch.maximum(t1, t2).amin(-1)
    hit = (tmin <= tmax) & (tmin >= 0.0)
    return torch.where(hit, tmin, torch.full_like(tmin, 1e9)).amin(-1)


class Bank:
    """Layouts stored together (padded to one size): `L` layouts, `per` duels on each, duels b0 .. b0 + L * per."""
    def __init__(self, lays, per, b0, dev, D=None, home=None, proc=False):
        import procgen
        self.lays, self.per, self.b0, self.dev, self.proc, self.home = lays, per, b0, dev, proc, home
        L = self.L = len(lays)
        self.b1 = b0 + L * per
        Ka = K_PROC if proc else max(1, max(int((~self._rot(l))[:l["n_solid"]].sum()) for l in lays))
        Ko = 0 if proc else max(int(self._rot(l)[:l["n_solid"]].sum()) for l in lays)
        Kb = K_PROC if proc else max(l["bC"].shape[0] for l in lays)
        n = self.n = N_PROC if proc else max(l["P"].shape[0] for l in lays)
        G = N_PROC if proc else max(l["grid"].shape[0] for l in lays)
        z = lambda *s: torch.zeros(*s, device=dev)
        self.aLo, self.aHi = torch.full((L, Ka, 3), FAR - 1.0, device=dev), torch.full((L, Ka, 3), FAR, device=dev)
        self.oC, self.oH = torch.full((L, Ko, 3), FAR, device=dev), torch.full((L, Ko, 3), 0.1, device=dev)
        self.oR = torch.eye(3, device=dev).repeat(L, Ko, 1, 1)
        self.bC, self.bH = torch.full((L, Kb, 3), FAR, device=dev), torch.full((L, Kb, 3), 0.1, device=dev)
        self.bR = None if proc or Ko == 0 else torch.eye(3, device=dev).repeat(L, Kb, 1, 1)
        self.P = torch.full((L, n, 3), 1e6, device=dev)
        self.nbr = torch.arange(n, device=dev).view(1, n, 1).repeat(L, 1, procgen.DEG)
        self.w = torch.full((L, n, procgen.DEG), 1e9, device=dev)
        self.D = torch.full((L, n, n), 1e9, device=dev)
        self.grid = torch.full((L, G), -1, dtype=torch.long, device=dev)
        self.cs, self.hx, self.hz = z(L), z(L), z(L)
        self.nx, self.ny, self.nz = [torch.ones(L, dtype=torch.long, device=dev) for _ in range(3)]
        self.tops = torch.full((L, T_PAD), 1e9, device=dev)
        for i, lay in enumerate(lays):
            self.put(i, lay, None if D is None else D[i])

    @staticmethod
    def _rot(l):
        if "bR" not in l:
            return torch.zeros(l["bC"].shape[0], dtype=torch.bool, device=l["bC"].device)
        R = l["bR"]
        return ((R[:, 0, 0] - 1).abs() > 1e-4) | ((R[:, 1, 1] - 1).abs() > 1e-4) | ((R[:, 2, 2] - 1).abs() > 1e-4)

    def put(self, i, lay, D=None):
        """Layout `lay` into row i."""
        import procgen
        dev = self.dev
        self.lays[i] = lay
        rot = self._rot(lay)
        ns = lay["n_solid"]
        C, Hh = lay["bC"], lay["bH"]
        a = (~rot[:ns]).nonzero().squeeze(-1)
        self.aLo[i], self.aHi[i] = FAR - 1.0, FAR
        self.aLo[i, :a.numel()] = C[a] - Hh[a]
        self.aHi[i, :a.numel()] = C[a] + Hh[a]
        o = rot[:ns].nonzero().squeeze(-1)
        if o.numel():
            self.oC[i, :o.numel()], self.oH[i, :o.numel()], self.oR[i, :o.numel()] = C[o], Hh[o], lay["bR"][o]
        k = C.shape[0]
        self.bC[i], self.bH[i] = FAR, 0.1
        self.bC[i, :k], self.bH[i, :k] = C, Hh
        if self.bR is not None:
            self.bR[i, :k] = lay["bR"]
        n = lay["P"].shape[0]
        self.P[i] = 1e6
        self.P[i, :n] = lay["P"]
        self.nbr[i] = torch.arange(self.n, device=dev).view(self.n, 1)
        self.nbr[i, :n] = lay["nbr"]
        real = self.nbr[i] != torch.arange(self.n, device=dev).view(self.n, 1)
        self.w[i] = torch.where(real, (self.P[i][self.nbr[i]] - self.P[i].unsqueeze(1)).norm(dim=-1), torch.full_like(self.w[i], 1e9))
        if D is None:
            D = procgen.all_pairs(self.nbr[i:i + 1], self.w[i:i + 1])[0]
        self.D[i] = 1e9
        self.D[i, :D.shape[0], :D.shape[1]] = D
        self.grid[i] = -1
        self.grid[i, :lay["grid"].shape[0]] = lay["grid"]
        self.cs[i], self.hx[i], self.hz[i] = lay["cs"], lay["nx"] * lay["cs"] * 0.5, lay["nz"] * lay["cs"] * 0.5
        self.nx[i], self.ny[i], self.nz[i] = lay["nx"], lay["ny"], lay["nz"]
        self.tops[i] = 1e9
        self.tops[i, :lay["ny"] - 1] = torch.as_tensor(lay["tops"], device=dev)

    # --- rays -----------------------------------------------------------------------
    def cast(self, o, d, best, lsel=None):
        """o, d (M, 3), best (M,). lsel None: the rays are this bank's duels in order, the same number each;
        else lsel (M,) is each ray's layout row."""
        M = o.shape[0]
        if M == 0:
            return best
        L = self.L
        K = self.aLo.shape[1]
        if lsel is None:
            m = M // L
            oo, dd = o.view(L, m, 1, 3), d.view(L, m, 1, 3)
            lim = 48_000_000
            if L > 1:
                step = max(1, lim // (m * K * 3))
                parts = [_slab(oo[i:i + step], dd[i:i + step], self.aLo[i:i + step].unsqueeze(1), self.aHi[i:i + step].unsqueeze(1)) for i in range(0, L, step)]
            else:
                step = max(1, lim // (K * 3))
                parts = [_slab(oo[:, i:i + step], dd[:, i:i + step], self.aLo.unsqueeze(1), self.aHi.unsqueeze(1)) for i in range(0, m, step)]
            t = torch.cat(parts, 0 if L > 1 else 1).reshape(M)
        elif L == 1:
            t = _slab(o.view(1, M, 1, 3), d.view(1, M, 1, 3), self.aLo.unsqueeze(1), self.aHi.unsqueeze(1)).reshape(M)
        else:
            t = _slab(o.view(M, 1, 1, 3), d.view(M, 1, 1, 3), self.aLo[lsel].unsqueeze(1), self.aHi[lsel].unsqueeze(1)).reshape(M)
        best = torch.minimum(best, t)
        if self.oC.shape[1]:
            # Oriented boxes (the gym's hoop segments); venue banks hold one layout.
            oR, oC, oH = self.oR[0], self.oC[0], self.oH[0]
            ol = torch.einsum("kji,mkj->mki", oR, o.unsqueeze(1) - oC.unsqueeze(0))
            dl = torch.einsum("kji,mj->mki", oR, d)
            dl = torch.where(dl.abs() < 1e-8, torch.full_like(dl, 1e-8), dl)
            best = torch.minimum(best, _slab(ol, dl, -oH.unsqueeze(0), oH.unsqueeze(0)))
        return best

    def nearest_box(self, p):
        """p (M, 3), this bank's whoops in order. -> distance to the nearest box (M,), and the vector from the
        closest point on it to p, world frame (M, 3)."""
        L = self.L
        M = p.shape[0]
        m = M // L
        q = p.view(L, m, 1, 3) - self.bC.unsqueeze(1)
        if self.bR is not None:
            q = torch.einsum("lkji,lmkj->lmki", self.bR, q)
        Hh = self.bH.unsqueeze(1)
        dl = q - torch.maximum(torch.minimum(q, Hh), -Hh)
        dist = dl.norm(dim=-1)
        k = dist.argmin(-1)
        dmin = torch.gather(dist, 2, k.unsqueeze(-1)).squeeze(-1)
        v = torch.gather(dl, 2, k.view(L, m, 1, 1).expand(-1, -1, 1, 3)).squeeze(2)
        if self.bR is not None:
            Rk = self.bR[torch.arange(L, device=p.device).view(L, 1), k]
            v = torch.einsum("lmij,lmj->lmi", Rk, v)
        return dmin.reshape(M), v.reshape(M, 3)

    # --- routes ---------------------------------------------------------------------
    def cell(self, p, l):
        ix = torch.floor((p[:, 0] + self.hx[l]) / self.cs[l]).long().clamp(min=0)
        iz = torch.floor((p[:, 2] + self.hz[l]) / self.cs[l]).long().clamp(min=0)
        ix, iz = torch.minimum(ix, self.nx[l] - 1), torch.minimum(iz, self.nz[l] - 1)
        iy = (p[:, 1:2] >= self.tops[l]).long().cumprod(-1).sum(-1)
        c = self.grid[l, (iy * self.nz[l] + iz) * self.nx[l] + ix]
        bad = (c < 0).nonzero().squeeze(-1)
        if bad.numel():
            c = c.clone()
            for i in range(0, bad.numel(), 4096):
                bb = bad[i:i + 4096]
                c[bb] = ((p[bb].unsqueeze(1) - (self.P[l[bb]] if self.L > 1 else self.P)) ** 2).sum(-1).argmin(-1)
        return c

    def route(self, a, b, l):
        ca, cb = self.cell(a, l), self.cell(b, l)
        nb = self.nbr[l, ca]
        cost = self.D[l.unsqueeze(-1), nb, cb.unsqueeze(-1)] + self.w[l, ca]
        # A grid is full of equally short ways on: the next point is the middle of every one within 5 cm of the best.
        tie = (cost <= cost.amin(-1, keepdim=True) + 0.05).float().unsqueeze(-1)
        nxt = (self.P[l.unsqueeze(-1), nb] * tie).sum(1) / tie.sum(1)
        dd = self.D[l, ca, cb]
        direct = (ca == cb) | (dd > 1e8)
        tgt = torch.where(direct.unsqueeze(-1), b, nxt)
        v = tgt - a
        return v / v.norm(dim=-1, keepdim=True).clamp(min=1e-6), torch.where(direct, (a - b).norm(dim=-1), dd)


class Geometry:
    """Every duel's arena. `spec`: a list of ("proc", layouts, duels_each) and (venue_id, duels) rows; venues are
    the real exports (data/arena*.json). Duels are laid out bank after bank, layout after layout."""
    def __init__(self, spec, dev, seed=0):
        import numpy as np
        import procgen
        from consts import Consts, venue_json
        self.dev = dev
        self.rng = np.random.default_rng(seed)
        self.banks = []
        self.venue_rules = {}
        b0 = 0
        for row in spec:
            if row[0] == "proc":
                lays = [procgen.gen_layout(self.rng, max_cells=N_PROC, k_max=K_PROC) for _ in range(row[1])]
                D = self._finish(lays)
                bank = Bank(lays, row[2], b0, dev, D, proc=True)
            else:
                cv = Consts(venue_json(row[0]))
                lay = procgen.layout_from_export(cv.geo, dev)
                self.venue_rules[row[0]] = rules_row(cv)
                bank = Bank([lay], row[1], b0, dev, home=row[0])
            self.banks.append(bank)
            b0 = bank.b1
        self.B = b0
        B = self.B
        Lt = sum(bk.L for bk in self.banks)
        Fm = max(max(l["free"].shape[0] for l in bk.lays) for bk in self.banks)
        Fm = max(Fm, N_PROC)
        z = lambda *s: torch.zeros(*s, device=dev)
        self.free, self.n_free = z(Lt, Fm, 3), torch.ones(Lt, dtype=torch.long, device=dev)
        self.cover, self.n_cover = z(Lt, Fm, 3), torch.ones(Lt, dtype=torch.long, device=dev)
        self.lay = torch.zeros(B, dtype=torch.long, device=dev)
        self.pads, self.pad_yaw = z(B, 4, 3), z(B, 4)
        self.spots, self.n_spots = z(B, 16, 3), torch.zeros(B, dtype=torch.long, device=dev)
        self.hub, self.arm_h, self.arm_rate = z(B, 3), torch.full((B, 3), 0.1, device=dev), z(B)
        self.hub[:, 1] = -500.0
        self.top = z(B)
        self.home = torch.full((B,), -1, dtype=torch.long, device=dev)       # index into VENUE_IDS, or -1
        l0 = 0
        for bk in self.banks:
            bk.l0 = l0
            for i in range(bk.L):
                self._per_layout(bk, i)
            if bk.home in VENUE_IDS:
                self.home[bk.b0:bk.b1] = VENUE_IDS.index(bk.home)
            l0 += bk.L
        self.has_arm = bool((self.arm_rate != 0).any())

    def _finish(self, lays):
        import procgen
        D = procgen.finish_layouts(lays, self.dev, self.rng)
        return D

    def _per_layout(self, bk, i):
        lay = bk.lays[i]
        g = bk.l0 + i
        nf, nc = lay["free"].shape[0], lay["cover"].shape[0]
        self.free[g, :nf], self.n_free[g] = lay["free"], nf
        self.cover[g, :nc], self.n_cover[g] = lay["cover"], nc
        a, b = bk.b0 + i * bk.per, bk.b0 + (i + 1) * bk.per
        self.lay[a:b] = g
        npad = lay["pads"].shape[0]
        self.pads[a:b] = lay["pads"][torch.arange(4, device=self.dev) % npad]
        self.pad_yaw[a:b] = lay["pad_yaw"][torch.arange(4, device=self.dev) % npad]
        ns = lay["spots"].shape[0]
        self.spots[a:b] = 0.0
        self.spots[a:b, :ns] = lay["spots"]
        self.n_spots[a:b] = ns
        self.top[a:b] = float(lay["half"][1])
        if "hub" in lay:
            self.hub[a:b], self.arm_h[a:b], self.arm_rate[a:b] = lay["hub"], lay["arm_h"], lay["arm_rate"]

    def regen(self, n):
        """Replace n procedural layouts with new ones. Returns the mask (B,) of duels whose arena changed."""
        import procgen
        mask = torch.zeros(self.B, dtype=torch.bool, device=self.dev)
        for bk in self.banks:
            if not bk.proc:
                continue
            rows = self.rng.choice(bk.L, size=min(n, bk.L), replace=False)
            lays = [procgen.gen_layout(self.rng, max_cells=N_PROC, k_max=K_PROC) for _ in rows]
            D = self._finish(lays)
            for j, i in enumerate(rows):
                i = int(i)
                bk.put(i, lays[j], D[j])
                self._per_layout(bk, i)
                mask[bk.b0 + i * bk.per:bk.b0 + (i + 1) * bk.per] = True
        return mask

    # ---------------------------------------------------------------------------------
    def rand_free(self, duel, m=None, cover=False):
        """Random free cells (or cover cells) of the given duels' arenas: (k, 3), or (k, m, 3)."""
        tab, cnt = (self.cover, self.n_cover) if cover else (self.free, self.n_free)
        l = self.lay[duel]
        shape = (duel.shape[0],) if m is None else (duel.shape[0], m)
        nl = cnt[l] if m is None else cnt[l].unsqueeze(-1)
        j = (torch.rand(*shape, device=self.dev) * nl).long()
        j = torch.minimum(j, nl - 1)
        return tab[l, j] if m is None else tab[l.unsqueeze(-1), j]

    def raycast(self, o, d, maxd, duel=None, arm_ang=None):
        """Distance to the first box along rays o + t d (M,3), capped at maxd (M,) or a float.
        duel None: M = B * q rays, q for each duel in order; else each ray's duel (M,).
        arm_ang (B,): the gym's windmill arm angle per duel, or None to ignore the arm."""
        M = o.shape[0]
        best = maxd.clone() if torch.is_tensor(maxd) else torch.full((M,), float(maxd), device=o.device)
        d = torch.where(d.abs() < 1e-8, torch.full_like(d, 1e-8), d)
        if duel is None:
            q = M // self.B
            for bk in self.banks:
                sl = slice(bk.b0 * q, bk.b1 * q)
                best[sl] = bk.cast(o[sl], d[sl], best[sl])
            if arm_ang is not None and self.has_arm:
                duel = torch.arange(self.B, device=o.device).repeat_interleave(q)
        else:
            for bk in self.banks:
                sel = ((duel >= bk.b0) & (duel < bk.b1)).nonzero().squeeze(-1)
                if sel.numel():
                    best[sel] = bk.cast(o[sel], d[sel], best[sel], (duel[sel] - bk.b0) // bk.per)
        if arm_ang is not None and self.has_arm:
            ang = arm_ang[duel]
            ol, dl = self._arm_rot(o - self.hub[duel], ang), self._arm_rot(d, ang)
            dl = torch.where(dl.abs() < 1e-8, torch.full_like(dl, 1e-8), dl)
            ah = self.arm_h[duel]
            t1 = (-ah - ol) / dl
            t2 = (ah - ol) / dl
            tmin = torch.minimum(t1, t2).amax(-1)
            tmax = torch.maximum(t1, t2).amin(-1)
            hit = (tmin <= tmax) & (tmin >= 0.0)
            best = torch.minimum(best, torch.where(hit, tmin, torch.full_like(tmin, 1e9)))
        return best

    def nearest_box(self, p):
        """All N whoops: distance to the nearest box, and the vector from it to the whoop (world)."""
        dm, vv = [], []
        for bk in self.banks:
            a, b = bk.nearest_box(p[2 * bk.b0:2 * bk.b1])
            dm.append(a)
            vv.append(b)
        return torch.cat(dm), torch.cat(vv)

    def route(self, a, b):
        """All N whoops: (unit vector towards the next point of the shortest route from a to b, route length)."""
        dd, ll = [], []
        for bk in self.banks:
            sl = slice(2 * bk.b0, 2 * bk.b1)
            l = torch.arange(bk.L, device=self.dev).repeat_interleave(2 * bk.per)
            x, y = bk.route(a[sl], b[sl], l)
            dd.append(x)
            ll.append(y)
        return torch.cat(dd), torch.cat(ll)

    def dist(self, a, b):
        return self.route(a, b)[1]

    def toward(self, a, b):
        return self.route(a, b)[0]

    def _arm_rot(self, v, ang):
        """World vector -> the windmill arm's frame (the arm is Ry(ang) at the hub)."""
        ca, sa = torch.cos(ang), torch.sin(ang)
        return torch.stack([ca * v[:, 0] - sa * v[:, 2], v[:, 1], sa * v[:, 0] + ca * v[:, 2]], -1)

    def _arm_unrot(self, v, ang):
        ca, sa = torch.cos(ang), torch.sin(ang)
        return torch.stack([ca * v[:, 0] + sa * v[:, 2], v[:, 1], -sa * v[:, 0] + ca * v[:, 2]], -1)


# ---- Rules ---------------------------------------------------------------------------
VENUE_IDS = ["gym", "mansion", "neon"]
RULE_KEYS = ["dmg", "ball_speed", "ball_g", "ball_life", "heat_max", "heat_cool", "heat_delay", "heat_resume", "rapid_cools", "shield_hits", "repair_hp", "respawn", "emp_on", "rof"]
KIND_NAMES = ["repair", "rapid", "triple", "shield", "turbo", "mini", "emp"]


def rules_row(cv):
    """A venue's rule row (arena_data.gd VENUES, as exported) as the numbers the simulator uses."""
    vr, r = cv.raw.get("venue_rules", {}), cv.rules
    have = vr.get("pickups", KIND_NAMES)
    w = [1.0 if nm in have else 0.0 for nm in KIND_NAMES]
    emp_on = "seeker" not in have and "emp" in have          # (in the gym kind 6 stands for the three unmodelled ones)
    if not emp_on:
        w[6] = 1.0 if any(nm in have for nm in ("emp", "seeker", "bouncy")) else 0.0
    sp = float(vr.get("pellet_speed", 0.0))
    return {"dmg": float(vr.get("pellet_damage", r["pellet_damage"])), "ball_speed": sp if sp > 0 else cv.shoot_speed, "ball_g": float(vr.get("pellet_gravity", 0.0)),
            "ball_life": float(vr.get("pellet_life", r["pellet_life"])), "heat_max": float(vr.get("heat_max", 0.0)), "heat_cool": float(vr.get("heat_cool", 0.0)),
            "heat_delay": float(vr.get("heat_delay", 0.0)), "heat_resume": float(vr.get("heat_resume", 0.0)), "rapid_cools": float(bool(vr.get("rapid_cools", False))),
            "shield_hits": float(vr.get("shield_hits", r["shield_hits"])), "repair_hp": float(vr.get("repair_hp", r["repair_hp"])), "respawn": float(vr.get("respawn", r["pickup_respawn"])),
            "emp_on": float(emp_on), "rof": cv.gun_rate_of_fire, "kind_w": w}


class Config:
    def __init__(self, **kw):
        self.banks = [("proc", 256, 48), ("gym", 2048), ("mansion", 2048)]      # 16384 duels
        self.seed = 0
        self.act_every = 3            # policy at 20 Hz
        self.obs_delay = 2            # policy steps: 100 ms
        self.round_time = (50.0, 110.0)   # seconds on the clock at the start of an episode
        self.body_radius = 0.085      # the frame is 12 x 7 cm; a ball this size is a little fatter than it everywhere
        self.hold_max = 1.2           # a whoop may be held on its start for up to this long (half of them are not held)
        self.hit_radius = 0.67        # WHOOP_RADIUS + PELLET_HIT_PAD
        self.pellets = 24             # rapid fire doubles what can be in the air
        self.start_fx = 0.15          # with pickups on: chance a whoop starts the round already holding one
        self.start_hurt = 0.15        # ... and chance it starts already hurt (a repair kit is then worth the trip)
        self.pickups = 0.8            # share of rounds with the arena's pickups in play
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
        self.home_rules = 0.6         # a real venue's duels: share fought under that venue's own rule row
        self.rule_rows = 0.3          # otherwise: share fought under one of `rule_venues`' rows, the rest under random rules
        self.rule_venues = ["gym", "mansion"]      # (The Glow Pit's row is held out; its arcing gun is inside the random range)
        self.fixed_rules = None       # tests: every duel under this row (a dict as rules_row() returns)
        self.hear = 0.8               # share of pilots that hear the opponent's motors
        self.hints = 0.7              # share of pilots that get route hints (the rest fly as if the space had no route graph)
        self.hint_lat = (0.1, 1.2)    # seconds after losing sight before the route hint to the opponent appears
        for k, v in kw.items():
            setattr(self, k, v)


class DogfightEnv:
    def __init__(self, c, cfg, device="cuda"):
        self.c = c
        self.cfg = cfg
        self.dev = device
        self.geo = Geometry(cfg.banks, device, cfg.seed)
        self.nav = self.geo
        self.B = self.geo.B
        self.N = 2 * self.B
        cfg.num_envs = self.B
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
        self.pg = z(N, cfg.pellets)
        self.pi = torch.zeros(N, dtype=torch.long, device=dev)
        self.obs_buf = z(cfg.obs_delay + 1, N, OBS_DELAYED)
        self.rays_local = torch.tensor(ray_dirs(), device=dev)
        self.ar = torch.arange(N, device=dev)
        self.opp = self.ar ^ 1
        self.duel = self.ar // 2
        # Per-episode statistics (read and cleared by the trainer).
        self.ep_dealt = z(N)
        self.ep_shots = z(N)
        self.ep_hits = z(N)
        self.ep_bumps = z(N)
        self.ep_ground = z(N)
        self.ep_len = z(B)
        self.ep_los = z(N)
        self.rays = torch.full((N, N_RAYS), RAY_RANGE, device=dev)
        self.last_seen_v = z(N, 3)
        self.hit_dir = z(N, 3)
        self.hit_t = torch.full((N,), 99.0, device=dev)
        self.round_t = z(B)
        self.zlat = z(N, 2)
        self.hold = z(N)
        self.ep_knocks = z(N)
        # Pickups (features/dogfight/pickups.gd). Kinds: 0 repair, 1 rapid, 2 triple, 3 shield, 4 turbo, 5 mini,
        # 6 EMP (or, under the gym's rules, the three kinds not modelled here: taking one does nothing).
        nS = 16
        self.pk_on = torch.zeros(B, nS, dtype=torch.bool, device=dev)
        self.pk_live = torch.zeros(B, nS, dtype=torch.bool, device=dev)
        self.pk_kind = torch.zeros(B, nS, dtype=torch.long, device=dev)
        self.pk_t = z(B, nS)
        # The rules, per duel (every whoop carries its duel's): see RULE_KEYS.
        self.rule_rows = {v: rules_row(Consts(venue_json(v))) for v in VENUE_IDS}
        self.rule_tab = torch.tensor([[self.rule_rows[v][k] for k in RULE_KEYS] for v in VENUE_IDS], device=dev)
        self.kind_tab = torch.tensor([self.rule_rows[v]["kind_w"] for v in VENUE_IDS], device=dev)
        self.rule_pick = torch.tensor([VENUE_IDS.index(v) for v in cfg.rule_venues], device=dev)
        for k in RULE_KEYS:
            setattr(self, k, z(N))
        self.kind_w = torch.ones(B, 7, device=dev)
        self.rules_obs = z(N, N_RULES)
        self.heat = z(N)
        self.overheated = torch.zeros(N, dtype=torch.bool, device=dev)
        self.stun = z(N)
        self.ep_hot = z(N)            # decisions spent overheated
        self.fx = z(N, 4)             # seconds left: rapid, triple, turbo, mini
        self.shield = z(N)            # hits the bubble still soaks
        self.shield_t = z(N)
        self.base_thrust = torch.ones(N, device=dev)
        self.base_drag = torch.ones(N, 1, device=dev)
        self.pmult = torch.ones(N, cfg.pellets, device=dev)
        self.pdist = z(N, cfg.pellets)
        ft = c.rules["fx_time"]
        self.fx_time = torch.tensor([ft["rapid"], ft["triple"], ft["turbo"], ft["mini"]], device=dev)
        self._fx_dt = torch.tensor([1.0, 0.0, 1.0, 1.0], device=dev)
        self.ep_pickups = z(N)
        # Senses beyond sight: hearing (a wandering error on the true position) and route hints.
        self.hear_on = torch.ones(N, dtype=torch.bool, device=dev)
        self.hear_n = z(N, 3)
        self.hints_on = torch.ones(N, dtype=torch.bool, device=dev)
        self.hint_lat = z(N)
        self.hint_force = None        # tests: (valid (N,3) bool, goals (N,3,3)) taken from the game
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

    def _draw_rules(self, idx):
        """The rules of the duels idx (k,): a real venue's row, or random ones that reach well past all three rows."""
        cfg, dev = self.cfg, self.dev
        k = idx.numel()
        U = lambda a, b: a + torch.rand(k, device=dev) * (b - a)
        half = lambda: torch.rand(k, device=dev) < 0.5
        zero = torch.zeros(k, device=dev)
        speed = torch.where(half(), torch.full((k,), self.c.shoot_speed, device=dev), U(25.0, 115.0))
        arc = (torch.rand(k, device=dev) < 0.45) & (speed < 75.0) | (torch.rand(k, device=dev) < 0.1)
        hot = half()
        hmax = U(6.0, 26.0).round()
        rnd = {"dmg": torch.exp(U(math.log(4.0), math.log(34.0))), "ball_speed": speed, "ball_g": torch.where(arc, U(1.5, 12.0), zero),
               "ball_life": U(1.2, 2.6), "heat_max": torch.where(hot, hmax, zero), "heat_cool": torch.where(hot, U(2.5, 9.0), zero),
               "heat_delay": torch.where(hot, U(0.15, 0.7), zero), "heat_resume": torch.where(hot, (hmax * U(0.15, 0.5)).round(), zero),
               "rapid_cools": half().float(), "shield_hits": U(3.0, 12.0).round(), "repair_hp": U(25.0, 60.0), "respawn": U(10.0, 30.0),
               "emp_on": half().float(), "rof": torch.where(half(), torch.full((k,), self.c.gun_rate_of_fire, device=dev), self.c.gun_rate_of_fire * torch.exp(U(math.log(0.6), math.log(1.6))))}
        vals = torch.stack([rnd[kk] for kk in RULE_KEYS], -1)
        kw = (torch.rand(k, 7, device=dev) < 0.8).float()
        kw[:, 0] = 1.0
        # A venue's row: at home in the real venues, and sometimes anywhere.
        home = self.geo.home[idx]
        u = torch.rand(k, device=dev)
        row = torch.where((home >= 0) & (u < cfg.home_rules), home, torch.full_like(home, -1))
        u2 = torch.rand(k, device=dev)
        anyrow = self.rule_pick[torch.randint(0, self.rule_pick.numel(), (k,), device=dev)]
        row = torch.where((row < 0) & (u2 < cfg.rule_rows), anyrow, row)
        use = row >= 0
        vals = torch.where(use.unsqueeze(-1), self.rule_tab[row.clamp(min=0)], vals)
        kw = torch.where(use.unsqueeze(-1), self.kind_tab[row.clamp(min=0)], kw)
        if cfg.fixed_rules is not None:
            fr = cfg.fixed_rules
            vals = torch.tensor([fr[kk] for kk in RULE_KEYS], device=dev).expand(k, -1)
            kw = torch.tensor(fr["kind_w"], device=dev).expand(k, -1)
        both = torch.stack([idx * 2, idx * 2 + 1], -1).reshape(-1)
        for j, kk in enumerate(RULE_KEYS):
            getattr(self, kk)[both] = vals[:, j].repeat_interleave(2)
        self.kind_w[idx] = kw

    def _rules_obs(self, n):
        """The rule inputs (148..161) of whoops n."""
        opp = n ^ 1
        return torch.stack([self.ball_speed[n] / 100.0, self.ball_g[n] / 10.0, self.ball_speed[n] * self.ball_life[n] / 100.0, self.dmg[n] / self.max_hp[n], self.dmg[n] / self.max_hp[opp],
                            6.0 / self.rof[n], self.heat_max[n] / 20.0, self.heat_cool[n] / 10.0, self.heat_delay[n], self.heat_resume[n] / 20.0, self.rapid_cools[n],
                            self.shield_hits[n] / 10.0, self.repair_hp[n] / self.max_hp[n], self.respawn[n] / 30.0], -1)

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
        self._draw_rules(idx)
        # Pads: the duel's two (0 and 1), or any two different ones; either way round.
        pa = torch.randint(0, 4, (k,), device=dev)
        pb = (pa + torch.randint(1, 4, (k,), device=dev)) % 4
        duel = torch.rand(k, device=dev) < 0.6
        flip = torch.rand(k, device=dev) < 0.5
        pa = torch.where(duel, torch.where(flip, torch.ones_like(pa), torch.zeros_like(pa)), pa)
        pb = torch.where(duel, 1 - pa, pb)
        ak = torch.arange(k, device=dev)
        p0, p1 = g.pads[idx, pa].clone(), g.pads[idx, pb].clone()
        y0, y1 = g.pad_yaw[idx, pa].clone(), g.pad_yaw[idx, pb].clone()
        mt = torch.zeros(2 * k, device=dev)
        # Somewhere else in the arena, already flying.
        u = torch.rand(k, device=dev)
        rnd = u < cfg.random_spawn + cfg.near_spawn
        near = u < cfg.near_spawn
        f0 = g.rand_free(idx)
        f1 = g.rand_free(idx)
        hidden = (u >= cfg.near_spawn) & (u < cfg.near_spawn + cfg.hidden_spawn)
        if near.any() or hidden.any():
            # Close and in sight / out of sight: the best of a few candidates.
            cand = g.rand_free(idx, 24)
            d = (cand - f0.unsqueeze(1)).norm(dim=-1)
            o = f0.unsqueeze(1).expand(-1, 24, -1).reshape(-1, 3)
            dv = (cand.reshape(-1, 3) - o)
            dn = dv.norm(dim=-1).clamp(min=1e-6)
            clear = (g.raycast(o, dv / dn.unsqueeze(-1), dn, idx.repeat_interleave(24)) >= dn - 1e-4).reshape(k, 24)
            score = torch.where(clear & (d > 3.0) & (d < 13.0), 2.0 + torch.rand_like(d), torch.where(clear & (d > 1.0), torch.rand_like(d), torch.full_like(d, -1.0)))
            f1n = cand[ak, score.argmax(-1)]
            f1 = torch.where(near.unsqueeze(-1), f1n, f1)
            score = torch.where(~clear & (d > 5.0), torch.rand_like(d), torch.full_like(d, -1.0))
            f1h = cand[ak, score.argmax(-1)]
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
        hp = cfg.hp_range[0] + torch.rand(2 * k, device=dev) * (cfg.hp_range[1] - cfg.hp_range[0])
        hp = torch.where(torch.rand(2 * k, device=dev) < 0.4, torch.full_like(hp, 100.0), hp)
        self.max_hp[both] = hp
        self.hp[both] = hp
        u2 = torch.rand(k, device=dev)
        nS = 16
        on = (u2 < cfg.pickups).unsqueeze(-1) & (torch.arange(nS, device=dev).unsqueeze(0) < g.n_spots[idx].unsqueeze(-1))
        self.pk_on[idx] = on
        self.pk_live[idx] = on
        self.pk_kind[idx] = torch.multinomial(self.kind_w[idx], nS, replacement=True)
        self.pk_t[idx] = 0.0
        # Mid-fight situations: someone already holds a pickup, someone is already hurt.
        if cfg.start_fx > 0:
            lucky = (torch.rand(2 * k, device=dev) < cfg.start_fx) & on[:, 0].repeat_interleave(2)
            what = torch.randint(0, 5, (2 * k,), device=dev)
            fx0 = torch.zeros(2 * k, 4, device=dev)
            for col in range(4):
                fx0[:, col] = torch.where(lucky & (what == col), (self.fx_time[col] * (0.4 + 0.6 * torch.rand(2 * k, device=dev))).ceil(), fx0[:, col])
            self.fx[both] = fx0
            shl = lucky & (what == 4)
            self.shield[both] = torch.where(shl, torch.rand(2 * k, device=dev) * self.shield_hits[both], torch.zeros(2 * k, device=dev)).ceil()
            self.shield_t[both] = torch.where(shl, torch.full((2 * k,), 20.0, device=dev), torch.zeros(2 * k, device=dev))
            hurt = torch.rand(2 * k, device=dev) < cfg.start_hurt
            self.hp[both] = torch.where(hurt, hp * (0.3 + 0.5 * torch.rand(2 * k, device=dev)), hp)
        self.rules_obs[both] = self._rules_obs(both)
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
            ls[:, 1] = torch.maximum(torch.minimum(ls[:, 1], g.top[idx].repeat_interleave(2) - 0.5), torch.full((2 * k,), 0.5, device=dev))
            self.last_seen[both] = torch.where(hb.unsqueeze(-1), ls, self.last_seen[both])
            self.unseen_t[both] = torch.where(hb, 3.0 + 20.0 * torch.rand(2 * k, device=dev), self.unseen_t[both])
        self.plife[both] = 0.0
        self.time_left[idx] = cfg.round_time[0] + torch.rand(k, device=dev) * (cfg.round_time[1] - cfg.round_time[0])
        self.arm[idx] = torch.rand(k, device=dev) * 2 * math.pi
        for t_ in (self.ep_dealt, self.ep_shots, self.ep_hits, self.ep_bumps, self.ep_knocks, self.ep_ground, self.ep_hot, self.ep_los, self.heat, self.stun):
            t_[both] = 0.0
        self.last_seen_v[both] = 0.0
        self.hit_dir[both] = 0.0
        self.hit_t[both] = 99.0
        self.round_t[idx] = 0.0
        self.overheated[both] = False
        self.zlat[both] = torch.rand(2 * k, 2, device=dev) * 2 - 1
        self.hold[both] = torch.where((torch.rand(2 * k, device=dev) < 0.5) & ~rr, torch.rand(2 * k, device=dev) * cfg.hold_max, torch.zeros(2 * k, device=dev))
        self.hear_on[both] = torch.rand(2 * k, device=dev) < cfg.hear
        self.hear_n[both] = torch.randn(2 * k, 3, device=dev)
        self.hints_on[both] = torch.rand(2 * k, device=dev) < cfg.hints
        self.hint_lat[both] = cfg.hint_lat[0] + torch.rand(2 * k, device=dev) * (cfg.hint_lat[1] - cfg.hint_lat[0])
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
        arm_rate = self.geo.arm_rate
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
            self.heat = torch.where(self.since_shot > self.heat_delay, (self.heat - self.heat_cool * c.dt).clamp(min=0.0), self.heat)
            self.overheated = self.overheated & (self.heat > self.heat_resume)
            # Scrambled by an EMP: the gyro twitches (as fighter / whoop do it in the game).
            st = self.stun > 0.0
            if st.any():
                tw = (torch.rand(N, 3, device=dev) * 2 - 1) * torch.tensor([14.0, 7.0, 14.0], device=dev) * c.dt
                s["w"] = torch.where(st.unsqueeze(-1), s["w"] + tw, s["w"])
            self.stun = (self.stun - c.dt).clamp(min=0.0)
            self.arm = torch.remainder(self.arm + arm_rate * c.dt, 2 * math.pi)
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
        self.hear_n = self.hear_n * (1.0 - dt_step / 2.0) + torch.randn(N, 3, device=dev) * math.sqrt(dt_step)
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
    def gun_frame(self):
        R, c = self.s["R"], self.c
        a = c.cam_init_pitch + self.s["cam"]
        ca, sa = torch.cos(a).unsqueeze(-1), torch.sin(a).unsqueeze(-1)
        return R[:, :, 0], R[:, :, 1] * ca + R[:, :, 2] * sa, R[:, :, 2] * ca - R[:, :, 1] * sa      # x, y (up), z (back)

    def _fire_tick(self):
        c, s, cfg = self.c, self.s, self.cfg
        go = self.fire & (self.cool <= 0.0) & ~self.overheated & (self.stun <= 0.0)
        g = go.nonzero().squeeze(-1)
        m = g.numel()
        if m == 0:
            return
        dev = self.dev
        gx, gy, gz = self.gun_frame()
        gx, gy, gz = gx[g], gy[g], gz[g]
        d = -gz
        cone = torch.deg2rad(c.gun_spread_deg + self.bloom[g])
        ang = torch.rand(m, device=dev) * 2 * math.pi
        r = cone * torch.sqrt(torch.rand(m, device=dev))
        d = d + gx * (torch.cos(ang) * torch.tan(r)).unsqueeze(-1) + gy * (torch.sin(ang) * torch.tan(r)).unsqueeze(-1)
        d = d / d.norm(dim=-1, keepdim=True)
        v = s["v"][g]
        speed = self.ball_speed[g] + (v * d).sum(-1).clamp(min=0.0)
        o = s["p"][g] + d * 0.3
        life = self.ball_life[g]
        grav = self.ball_g[g]
        v0 = d * speed.unsqueeze(-1)
        # Where the round meets the arena: six straight chords along its (possibly arcing) flight.
        wall = life.clone()
        K = 6
        up = torch.tensor([0.0, 1.0, 0.0], device=dev)
        pos = lambda tt: o + v0 * tt.unsqueeze(-1) - up * (0.5 * grav * tt * tt).unsqueeze(-1)
        a_ = torch.cat([pos(life * kk / K) for kk in range(K)], 0)
        b_ = torch.cat([pos(life * (kk + 1) / K) for kk in range(K)], 0)
        dv = b_ - a_
        ln = dv.norm(dim=-1).clamp(min=1e-6)
        hd = self.geo.raycast(a_, dv / ln.unsqueeze(-1), ln, self.duel[g].repeat(K)).view(K, m)
        ln = ln.view(K, m)
        for kk in range(K):
            th = life * (kk + (hd[kk] / ln[kk])) / K
            wall = torch.where((hd[kk] < ln[kk] - 1e-4) & (wall >= life), th, wall)
        sl = self.pi[g]
        self.pp[g, sl] = o
        self.pv[g, sl] = v0
        self.pg[g, sl] = grav
        self.pmult[g, sl] = torch.where(self.fx[g, 1] > 0, 3.0, 1.0)
        self.fx[g, 1] = (self.fx[g, 1] - 1.0).clamp(min=0.0)          # one pull of the triple shot used
        self.pdist[g, sl] = 0.0
        self.plife[g, sl] = life
        self.pwall[g, sl] = wall
        self.pi[g] = (sl + 1) % cfg.pellets
        self.cool[g] = 1.0 / self.rof[g] / torch.where(self.fx[g, 0] > 0, 2.0, 1.0)
        self.bloom[g] = (self.bloom[g] + c.gun_bloom_per_shot_deg).clamp(max=c.gun_bloom_max_deg)
        self.since_shot[g] = 0.0
        self.ep_shots[g] += 1
        # One trigger pull, one unit of heat (not while RAPID FIRE cools the gun, where the rules say so).
        hot = go & (self.heat_max > 0.0) & ~((self.fx[:, 0] > 0) & (self.rapid_cools > 0.5))
        self.heat = torch.where(hot, self.heat + 1.0, self.heat)
        self.overheated = self.overheated | ((self.heat_max > 0.0) & (self.heat >= self.heat_max))
        # Recoil, as whoop.gd's _shoot().
        s["v"][g] = v - d * (c.gun_recoil_impulse / c.mass)
        s["w"][g] = s["w"][g] + gx * math.radians(c.gun_recoil_kick_deg)

    def _pellet_tick(self):
        """Moves every live pellet one tick; returns the damage each whoop takes (N,)."""
        c, cfg = self.c, self.cfg
        dt = c.dt
        live = self.plife > 0.0
        dmg = torch.zeros(self.N, device=self.dev)
        if not live.any():
            return dmg
        self.pv[..., 1] = self.pv[..., 1] - self.pg * dt          # gravity first, then the move (as pellets.gd)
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
        """Fly through a live pickup to take it; the spot refills with something else a while later."""
        c, s = self.c, self.s
        B, dev = self.B, self.dev
        r = c.rules
        self.fx = (self.fx - self._fx_dt * dt_step).clamp(min=0.0)          # (triple shot is counted in pulls: _fire_tick)
        self.shield_t = (self.shield_t - dt_step).clamp(min=0.0)
        self.shield = torch.where(self.shield_t > 0, self.shield, torch.zeros_like(self.shield))
        nS = 16
        d = (s["p"].view(B, 2, 1, 3) - self.geo.spots.view(B, 1, nS, 3)).norm(dim=-1)          # (B, 2, nS)
        can = (d < r["pickup_grab"]) & self.pk_live.unsqueeze(1) & ~held.view(B, 2, 1)
        can[:, 1] = can[:, 1] & ~can[:, 0]                 # both at once: whoop 0 has it
        if can.any():
            kind = self.pk_kind.unsqueeze(1).expand(-1, 2, -1)
            got = lambda kk: (can & (kind == kk)).any(-1).reshape(-1)
            g0 = got(0)
            self.hp = torch.where(g0, torch.minimum(self.max_hp, self.hp + self.repair_hp), self.hp)
            g6 = got(6) & (self.emp_on > 0.5)
            near = (s["p"] - s["p"][self.opp]).norm(dim=-1) < 9.0
            self.stun = torch.where((g6[self.opp]) & near, torch.full_like(self.stun, 1.8), self.stun)
            for col, kk in ((0, 1), (1, 2), (2, 4), (3, 5)):
                self.fx[:, col] = torch.where(got(kk), self.fx_time[col], self.fx[:, col])
            g3 = got(3)
            self.shield = torch.where(g3, self.shield_hits, self.shield)
            self.shield_t = torch.where(g3, torch.full_like(self.shield_t, r["fx_time"]["shield"]), self.shield_t)
            self.ep_pickups += can.any(-1).reshape(-1).float()
            taken = can.any(1)
            self.pk_live = self.pk_live & ~taken
            self.pk_t = torch.where(taken, self.respawn[0::2].unsqueeze(-1).expand(-1, nS), self.pk_t)
        self.pk_t = (self.pk_t - dt_step).clamp(min=0.0)
        back = self.pk_on & ~self.pk_live & (self.pk_t <= 0.0)
        if back.any():
            self.pk_live = self.pk_live | back
            self.pk_kind = torch.where(back, torch.multinomial(self.kind_w, nS, replacement=True), self.pk_kind)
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
        """Sphere against the arena's boxes: push out, bounce, scrub, and knock the attitude.
        Returns the impact speed (N,). Deliberately harsher and noisier than the game's contacts."""
        s, g, cfg, c = self.s, self.geo, self.cfg, self.c
        r = cfg.body_radius
        p = s["p"]
        N = self.N
        dmin, vec = g.nearest_box(p)
        touching = dmin < r
        self.ground = torch.zeros_like(touching)
        imp = torch.zeros(N, device=self.dev)
        # The gym's windmill arm.
        arm_hit = torch.zeros_like(touching)
        if g.has_arm:
            arm_ang = self.arm.repeat_interleave(2)
            ah = g.arm_h.repeat_interleave(2, 0)
            ql = g._arm_rot(p - g.hub.repeat_interleave(2, 0), arm_ang)
            da = ql - torch.maximum(torch.minimum(ql, ah), -ah)
            dist_a = da.norm(dim=-1)
            arm_hit = dist_a < r
        if not (touching.any() or arm_hit.any()):
            return imp
        # A centre already inside a box (fast and thin): use where it came from.
        inside = dmin < 1e-5
        if inside.any():
            _, vp = g.nearest_box(p_prev)
            vec = torch.where(inside.unsqueeze(-1), vp, vec)
        n = vec / vec.norm(dim=-1, keepdim=True).clamp(min=1e-6)
        pen = torch.where(inside, torch.zeros_like(dmin), r - dmin)
        if g.has_arm:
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
        los = g.raycast(a, d / dist.unsqueeze(-1), dist, None, self.arm) >= dist - 1e-4
        self.los = los.repeat_interleave(2)
        _, Hm = self.heading()
        dirs = torch.einsum("nji,rj->nri", Hm, self.rays_local)      # world = Hm^T local (Hm rows are the frame axes)
        o = p.unsqueeze(1).expand(-1, N_RAYS, -1).reshape(-1, 3)
        t = g.raycast(o, dirs.reshape(-1, 3), RAY_RANGE, None, self.arm)
        self.rays = t.view(self.N, N_RAYS)
        seen = self.los
        self.last_seen = torch.where(seen.unsqueeze(-1), p[self.opp], self.last_seen)
        self.last_seen_v = torch.where(seen.unsqueeze(-1), s["v"][self.opp], self.last_seen_v)
        self.unseen_t = torch.where(seen, torch.zeros_like(self.unseen_t), self.unseen_t + self.cfg.act_every * self.c.dt)
        self.ep_los += seen.float()

    def heard(self):
        """Where each whoop hears the other: (position (N,3), valid (N,))."""
        p = self.s["p"]
        rel = p[self.opp] - p
        dist = rel.norm(dim=-1)
        err = self.hear_n * torch.tensor([1.0, 0.5, 1.0], device=self.dev) * (0.5 + 0.08 * dist).unsqueeze(-1)
        return p[self.opp] + err, self.hear_on & (dist < HEAR_RANGE)

    def build_obs(self):
        """The undelayed features (see OBS_LAYOUT) and the critic's extras, from the current state."""
        c, s, cfg = self.c, self.s, self.cfg
        opp = self.opp
        yaw, Hm = self.heading()
        R = s["R"]
        hv = lambda v: torch.einsum("nij,nj->ni", Hm, v)
        u1 = lambda x: x.float().unsqueeze(-1)
        p, v = s["p"], s["v"]
        vis = self.los.float().unsqueeze(-1)
        tgt = torch.where(self.los.unsqueeze(-1), p[opp], self.last_seen)
        rel = tgt - p
        dist = rel.norm(dim=-1, keepdim=True).clamp(min=1e-6)
        dirw = rel / dist
        gx, gy, gz = self.gun_frame()
        ing = lambda d_: torch.stack([(d_ * gx).sum(-1), (d_ * gy).sum(-1), (d_ * gz).sum(-1)], -1)
        ogun = -gz[opp]
        # The firing solution: lead the target by the round's time of flight, and aim above by its drop.
        tof = dist / self.ball_speed.unsqueeze(-1)
        at = rel + v[opp] * vis * tof
        at[:, 1] = at[:, 1] + 0.5 * self.ball_g * tof.squeeze(-1) ** 2
        sol = at / at.norm(dim=-1, keepdim=True).clamp(min=1e-6)
        hp_, hvalid = self.heard()
        hrel = hp_ - p
        hdist = hrel.norm(dim=-1, keepdim=True).clamp(min=1e-6)
        hval = hvalid.float().unsqueeze(-1)
        E, Nz = False, True          # read exactly / with sensor noise
        parts = [
            (hv(v) / 10.0, Nz),
            (R[:, 1, :], Nz),                                             # R^T * UP
            (torch.einsum("nji,nj->ni", R, s["w"]) / 10.0, Nz),
            (u1(self.hp / self.max_hp), E),
            (u1(self.hp[opp] / self.max_hp[opp]), E),
            (u1(s["mt"]), Nz),
            (u1(s["cam"]), Nz),
            (u1(self.aim), E),
            (u1(self.cool * self.rof), E),
            (u1(self.bloom / c.gun_bloom_max_deg), E),
            (u1((self.recent / 50.0).clamp(max=2.0)), E),
            (u1(self.heat / self.heat_max.clamp(min=1.0)), E),
            (u1(self.overheated), E),
            (u1(self.stun > 0), E),
            (vis, E),
            (hv(dirw), Nz),
            (ld(dist), Nz),
            (hv(v[opp]) / 10.0 * vis, Nz),
            (ing(dirw), Nz),
            (ing(sol), Nz),
            ((tof / 2.0).clamp(max=1.0), Nz),
            (hv(ogun) * vis, Nz),
            (-(ogun * dirw).sum(-1, keepdim=True) * vis, Nz),
            (u1((self.unseen_t / 10.0).clamp(max=1.0)), E),
            (hv(self.last_seen_v) / 10.0, Nz),
            (hv(self.hit_dir), Nz),
            (u1((self.hit_t / 10.0).clamp(max=1.0)), E),
            (u1(self.aim[opp]) * vis, E),
            (u1(self.since_shot[opp] < 0.3) * vis, E),
            (u1(self.overheated[opp]) * vis, E),
            (u1(self.stun[opp] > 0) * vis, E),
            (u1((self.round_t.repeat_interleave(2) / 20.0).clamp(max=1.0)), E),
            (u1((self.time_left.repeat_interleave(2) / 40.0).clamp(0.0, 1.0)), E),
            (self.zlat, E),
            (hv(hrel / hdist) * hval, E),
            (ld(hdist) * hval, E),
            (hval, E),
            ((1.0 - torch.log1p(self.rays / 0.5) / RAY_LOG).clamp(min=0.0), Nz),
        ]
        parts += self._pickup_obs(hv, vis)
        parts += self._route_obs(hv, torch.where(hvalid.unsqueeze(-1), hp_, self.last_seen))
        parts.append((self.rules_obs, E))
        o = torch.cat([x for x, _ in parts], -1)
        if not hasattr(self, "_nm"):
            self._nm = torch.cat([torch.full((x.shape[1],), 1.0 if nz else 0.0, device=self.dev) for x, nz in parts])
            assert o.shape[1] == OBS_DELAYED, o.shape
        relt = p[opp] - p
        priv = torch.cat([hv(relt) / 20.0, hv(v[opp]) / 10.0, hv(ogun), (self.cool[opp] * self.rof).unsqueeze(-1),
                          self.aim[opp].float().unsqueeze(-1), self.los.float().unsqueeze(-1)], -1)
        return o, priv

    def _route_obs(self, hv, goal):
        """Which way to the opponent (heard, or last seen) and to the two nearest pickups, along the arena's routes."""
        p = self.s["p"]
        if self.hint_force is not None:
            valid, goals = self.hint_force
            ok = [valid[:, q] for q in range(3)]
            gl = [goals[:, q] for q in range(3)]
        else:
            ok = [self.hints_on & ~self.los & (self.unseen_t >= self.hint_lat), self.hints_on & self._pk_has[0], self.hints_on & self._pk_has[1]]
            gl = [goal, self._pk_pos[0], self._pk_pos[1]]
        out = []
        for q in range(3):
            dq, lq = self.geo.route(p, gl[q])
            m = ok[q].float().unsqueeze(-1)
            out += [(hv(dq) * m, True), (ld(lq).unsqueeze(-1) * m, True), (m, False)]
        return out

    def _pickup_obs(self, hv, vis):
        B, N = self.B, self.N
        nS = 16
        p = self.s["p"]
        rel = self.geo.spots.view(B, 1, nS, 3) - p.view(B, 2, 1, 3)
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
            parts += [(hv(dirw) * has.unsqueeze(-1), True), (torch.where(has, ld(dist), torch.ones_like(dist)).unsqueeze(-1), True), (onehot, False)]
        opp = self.opp
        mine = torch.cat([self.fx / self.fx_time, (self.shield / self.shield_hits.clamp(min=1.0)).unsqueeze(-1)], -1)
        theirs = torch.stack([(self.shield[opp] > 0).float(), ((self.fx[opp, 0] > 0) | (self.fx[opp, 1] > 0)).float(), (self.fx[opp, 2] > 0).float(), (self.fx[opp, 3] > 0).float()], -1) * vis
        return parts + [(mine, False), (theirs, False)]

    def observe(self):
        """Senses, then returns (actor obs (N, OBS_DIM), critic input) with the pilot's delay applied."""
        self.sense()
        o, priv = self.build_obs()
        if self.cfg.obs_noise > 0:
            o = o + torch.randn_like(o) * self.cfg.obs_noise * self._nm
        self.obs_buf = torch.roll(self.obs_buf, 1, 0)
        self.obs_buf[0] = o
        if self._fresh is not None and self._fresh.numel() > 0:
            self.obs_buf[:, self._fresh] = o[self._fresh].unsqueeze(0)      # a new episode: no stale view
            self._fresh = None
        delayed = self.obs_buf[self.cfg.obs_delay]
        return torch.cat([delayed, self.last_act], -1), torch.cat([o, priv], -1)

    def legacy_obs(self, n):
        """The gym's first observation layout (72 inputs: 66 seen two decisions late, then the last action) for
        whoops n, so the gym's Original (the_net.json) can fly as a frozen opponent here. Only meaningful in the
        gym (its place in the hall is among the inputs)."""
        c, s = self.c, self.s
        if not hasattr(self, "_leg_buf"):
            self._leg_buf = torch.zeros(3, self.N, 66, device=self.dev)
            self._leg_age = torch.zeros(self.N, dtype=torch.long, device=self.dev)
            dirs = []
            for i in range(12):
                az = math.radians(30.0 * i)
                dirs.append((math.sin(az), 0.0, -math.cos(az)))
            for el_deg, off in ((40.0, 0.0), (-40.0, 30.0)):
                el = math.radians(el_deg)
                for i in range(6):
                    az = math.radians(60.0 * i + off)
                    dirs.append((math.sin(az) * math.cos(el), math.sin(el), -math.cos(az) * math.cos(el)))
            dirs += [(0.0, 1.0, 0.0), (0.0, -1.0, 0.0)]
            self._leg_rays = torch.tensor(dirs, device=self.dev)
        opp = n ^ 1
        yaw, Hm = self.heading()
        yaw, Hm, R = yaw[n], Hm[n], s["R"][n]
        hv = lambda v: torch.einsum("nij,nj->ni", Hm, v)
        p, v = s["p"][n], s["v"][n]
        vis = self.los[n].float().unsqueeze(-1)
        rel = torch.where(self.los[n].unsqueeze(-1), s["p"][opp], self.last_seen[n]) - p
        dist = rel.norm(dim=-1, keepdim=True).clamp(min=1e-6)
        dirw = rel / dist
        gx, gy, gz = self.gun_frame()
        in_gun = torch.stack([(dirw * gx[n]).sum(-1), (dirw * gy[n]).sum(-1), (dirw * gz[n]).sum(-1)], -1)
        ogun = -gz[opp]
        dw = torch.einsum("nji,rj->nri", Hm, self._leg_rays).reshape(-1, 3)
        rays = self.geo.raycast(p.unsqueeze(1).expand(-1, 26, -1).reshape(-1, 3), dw, 10.0, self.duel[n].repeat_interleave(26), self.arm).view(-1, 26)
        u1 = lambda x: x.float().unsqueeze(-1)
        o = torch.cat([hv(v) / 10.0, R[:, 1, :], torch.einsum("nji,nj->ni", R, s["w"][n]) / 10.0, p[:, 1:2] / 12.0, u1(self.hp[n] / self.max_hp[n]), u1(self.hp[opp] / self.max_hp[opp]),
                       u1(s["mt"][n]), u1(s["cam"][n]), u1(self.aim[n]), u1(self.cool[n] * self.rof[n]), u1(self.bloom[n] / c.gun_bloom_max_deg), u1((self.recent[n] / 50.0).clamp(max=2.0)),
                       vis, hv(dirw), dist / 20.0, hv(s["v"][opp]) / 10.0 * vis, in_gun, hv(ogun) * vis, -(ogun * dirw).sum(-1, keepdim=True) * vis, u1((self.unseen_t[n] / 10.0).clamp(max=1.0)),
                       1.0 - rays / 10.0, u1((self.time_left[self.duel[n]] / 40.0).clamp(0.0, 1.0)), p / torch.tensor([20.0, 12.0, 12.0], device=self.dev), u1(torch.sin(yaw)), u1(torch.cos(yaw))], -1)
        # Its own 100 ms: a whoop that was not flown by it a step ago (a new round) starts with no stale view.
        new = (self.round_t[self.duel[n]] <= self.cfg.act_every * c.dt + 1e-6)
        buf = torch.roll(self._leg_buf[:, n], 1, 0)
        buf[0] = o
        buf = torch.where(new.view(1, -1, 1), o.unsqueeze(0), buf)
        self._leg_buf[:, n] = buf
        return torch.cat([buf[2], self.last_act[n]], -1)

    def regen(self, n):
        """New procedural arenas in place of n old ones; the duels in them start again. Returns their mask."""
        mask = self.geo.regen(n)
        self.reset(mask)
        return mask

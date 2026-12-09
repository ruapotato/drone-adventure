"""Procedural arenas for the general pilot: a wide family of box-built spaces, each with pads, pickup spots
and a coarse route grid (as nav.gd builds for the real venues), so no layout can be learned by heart.

Kinds: room (closet .. hangar, with clutter), house (rooms, doors, one to four storeys joined by shafts and
stair wells), maze (partial-height cover walls), open (a big volume with pillars, blocks, mezzanines) and
outdoor (ground, a few buildings and trees, no ceiling within sight).

Everything is laid out on the route grid (cell size `cs`), so doors and floor openings sit on cell centres
and the grid's links find them. A layout is a dict of numpy arrays (see `gen_layout`); `layout_from_export`
turns a real venue's export (godot/export_arena.gd) into the same thing.
"""
import math
import numpy as np
import torch

GROW = 0.35            # obstacles are fattened by this for the route grid (nav.gd uses 0.45 with 2 m cells)
STEPS = [(1, 0, 0), (0, 1, 0), (0, 0, 1), (1, 1, 0), (1, -1, 0), (1, 0, 1), (1, 0, -1), (0, 1, 1), (0, 1, -1)]
DEG = 18
KINDS = ["room", "house", "maze", "open", "outdoor"]
KIND_W = [0.22, 0.30, 0.18, 0.18, 0.12]


class _B:
    """Boxes being collected (lo, hi corners)."""
    def __init__(self):
        self.lo, self.hi = [], []

    def add(self, x0, y0, z0, x1, y1, z1):
        if x1 - x0 > 1e-3 and y1 - y0 > 1e-3 and z1 - z0 > 1e-3:
            self.lo.append((x0, y0, z0))
            self.hi.append((x1, y1, z1))

    def n(self):
        return len(self.lo)


def _mask_boxes(bx, mask, cs, hx, hz, y0, y1):
    """Solid cells of a floor slab (mask[z, x]) as few boxes: runs along x, merged over equal rows."""
    nz, nx = mask.shape
    open_runs = {}
    for iz in range(nz + 1):
        runs = []
        if iz < nz:
            ix = 0
            while ix < nx:
                if mask[iz, ix]:
                    j = ix
                    while j < nx and mask[iz, j]:
                        j += 1
                    runs.append((ix, j))
                    ix = j
                else:
                    ix += 1
        nxt = {}
        for r in runs:
            nxt[r] = open_runs.pop(r, iz)
        for (a, b), z_start in open_runs.items():
            bx.add(a * cs - hx, y0, z_start * cs - hz, b * cs - hx, y1, iz * cs - hz)
        open_runs = nxt


def _wall(bx, rng, axis, at, a0, a1, y0, hs, cs, off, doors, wall_h=None, t=None):
    """A wall on a cell boundary. axis 0: runs along x at z = at; axis 1: runs along z at x = at.
    a0..a1: the span in cells; doors: cell indices with an opening; off: the grid's low corner on the run axis."""
    t = t if t is not None else rng.uniform(0.15, 0.4)
    top = y0 + (wall_h if wall_h is not None else hs)

    def seg(s0, s1, ya, yb):
        if axis == 0:
            bx.add(s0, ya, at - t / 2, s1, yb, at + t / 2)
        else:
            bx.add(at - t / 2, ya, s0, at + t / 2, yb, s1)
    cur = a0 * cs + off
    for d in sorted(doors):
        w = min(cs - 0.3, rng.uniform(1.1, 2.4))
        mid = (d + 0.5) * cs + off
        seg(cur, mid - w / 2, y0, top)
        dh = rng.uniform(2.0, 2.6)
        if wall_h is None and rng.random() < 0.75 and dh < hs - 0.2:
            seg(mid - w / 2, mid + w / 2, y0 + dh, top)          # the lintel over a door (some are open to the ceiling)
        cur = mid + w / 2
    seg(cur, a1 * cs + off, y0, top)


def _bsp(rng, x0, x1, z0, z1, min_c, walls, depth, p_stop):
    """Split a block of cells into rooms; walls gets (axis, at_cell, span0, span1)."""
    w, d = x1 - x0, z1 - z0
    can_x, can_z = w >= 2 * min_c, d >= 2 * min_c
    if not (can_x or can_z) or (depth > 0 and rng.random() < p_stop):
        return
    if can_x and (not can_z or (w > d) == (rng.random() < 0.8)):
        s = int(rng.integers(x0 + min_c, x1 - min_c + 1))
        walls.append((1, s, z0, z1))
        _bsp(rng, x0, s, z0, z1, min_c, walls, depth + 1, p_stop)
        _bsp(rng, s, x1, z0, z1, min_c, walls, depth + 1, p_stop)
    else:
        s = int(rng.integers(z0 + min_c, z1 - min_c + 1))
        walls.append((0, s, x0, x1))
        _bsp(rng, x0, x1, z0, s, min_c, walls, depth + 1, p_stop)
        _bsp(rng, x0, x1, s, z1, min_c, walls, depth + 1, p_stop)


def _clutter(bx, rng, n, hx, hz, y0, hs, big=1.0, k_max=110):
    for _ in range(n):
        if bx.n() >= k_max:
            return
        u = rng.random()
        cx, cz = rng.uniform(-hx, hx), rng.uniform(-hz, hz)
        if u < 0.3:              # a pillar, floor to ceiling
            r = rng.uniform(0.15, 0.8) * big
            bx.add(cx - r, y0, cz - r, cx + r, y0 + hs, cz + r)
        elif u < 0.65:           # a block on the floor (furniture, a crate, a low wall)
            sx, sz = rng.uniform(0.3, 3.0) * big, rng.uniform(0.3, 3.0) * big
            h = min(rng.uniform(0.4, 2.6) * big, hs * 0.8)
            bx.add(cx - sx / 2, y0, cz - sz / 2, cx + sx / 2, y0 + h, cz + sz / 2)
        elif u < 0.85:           # something hanging or floating (a beam, a lamp, a shelf)
            sx, sz = rng.uniform(0.2, 4.0) * big, rng.uniform(0.2, 1.0) * big
            if rng.random() < 0.5:
                sx, sz = sz, sx
            h = rng.uniform(0.15, 0.8)
            y = y0 + rng.uniform(0.3, 1.0) * max(hs - h, 0.1)
            bx.add(cx - sx / 2, y, cz - sz / 2, cx + sx / 2, y + h, cz + sz / 2)
        else:                    # a slab of wall standing free
            ln, t = rng.uniform(1.0, 6.0) * big, rng.uniform(0.15, 0.5)
            h = min(rng.uniform(1.2, 4.0) * big, hs)
            sx, sz = (ln, t) if rng.random() < 0.5 else (t, ln)
            bx.add(cx - sx / 2, y0, cz - sz / 2, cx + sx / 2, y0 + h, cz + sz / 2)


def gen_layout(rng, kind=None, max_cells=768, k_max=112):
    """One random arena: {"kind", "half" (3), "lo"/"hi" (K,3) boxes, "cs", "nx","ny","nz", "ys" (ny), "tops" (ny-1)}.
    Pads, spots and the route grid are added by `finish_layouts` (on the GPU)."""
    kind = kind or KINDS[int(rng.choice(len(KINDS), p=KIND_W))]
    bx = _B()
    storeys = 1
    if kind == "room":
        L = math.exp(rng.uniform(math.log(4.0), math.log(70.0)))
        W = min(L, math.exp(rng.uniform(math.log(4.0), math.log(50.0)))) if rng.random() < 0.7 else math.exp(rng.uniform(math.log(4.0), math.log(50.0)))
        hs = rng.uniform(2.5, min(20.0, max(3.2, 0.5 * max(L, W))))
        cs = 1.0 if max(L, W) < 9 else 2.0
    elif kind == "house":
        L, W = rng.uniform(12.0, 64.0), rng.uniform(10.0, 44.0)
        storeys = int(rng.choice([1, 2, 3, 4], p=[0.3, 0.3, 0.25, 0.15]))
        hs = rng.uniform(2.7, 5.0)
        cs = 2.0
    elif kind == "maze":
        L, W = rng.uniform(16.0, 56.0), rng.uniform(12.0, 36.0)
        hs = rng.uniform(4.5, 12.0)
        cs = 2.0
    elif kind == "open":
        L, W = rng.uniform(24.0, 80.0), rng.uniform(16.0, 60.0)
        hs = rng.uniform(6.0, 22.0)
        cs = 2.0
    else:
        L, W = rng.uniform(60.0, 130.0), rng.uniform(50.0, 110.0)
        hs = 55.0
        cs = 4.0
    fly_h = hs if kind != "outdoor" else 14.0
    while True:
        nx, nz = max(2, int(round(L / cs))), max(2, int(round(W / cs)))
        nl = int(np.clip(round(fly_h / 3.5), 1, 4))
        if nx * nz * nl * storeys <= max_cells:
            break
        if nl > 2 and nx * nz * 2 * storeys <= max_cells:
            nl = 2
            break
        cs *= 1.5 if cs < 4 else 1.25
    hx, hz = nx * cs / 2, nz * cs / 2
    slab = rng.uniform(0.25, 0.5)
    H = storeys * hs + (storeys - 1) * slab
    # The shell: floor, ceiling, four walls.
    T = 1.0
    bx.add(-hx - T, -T, -hz - T, hx + T, 0.0, hz + T)
    bx.add(-hx - T, H, -hz - T, hx + T, H + T, hz + T)
    bx.add(-hx - T, 0.0, -hz - T, -hx, H, hz + T)
    bx.add(hx, 0.0, -hz - T, hx + T, H, hz + T)
    bx.add(-hx, 0.0, -hz - T, hx, H, -hz)
    bx.add(-hx, 0.0, hz, hx, H, hz + T)
    ys = []
    for s in range(storeys):
        y0 = s * (hs + slab)
        if nl == 1:
            ys.append(y0 + min(1.5, hs * 0.5))
        else:
            lo_y = min(1.5, fly_h / nl * 0.5)
            ys += [y0 + lo_y + (fly_h - 1.2 - lo_y) * i / (nl - 1) for i in range(nl)]
        if s > 0:
            # The floor of this storey, with openings (shafts, stair wells, sometimes a whole atrium).
            mask = np.ones((nz, nx), dtype=bool)
            for _ in range(int(rng.integers(1, 4))):
                big = rng.random() < 0.2
                need = 2 if cs < 1.6 else 1
                wx = int(rng.integers(need, max(need + 1, (nx // 2 if big else min(nx, need + 2)) + 1)))
                wz = int(rng.integers(need, max(need + 1, (nz // 2 if big else min(nz, need + 2)) + 1)))
                wx, wz = min(wx, nx), min(wz, nz)
                ax, az = int(rng.integers(0, nx - wx + 1)), int(rng.integers(0, nz - wz + 1))
                mask[az:az + wz, ax:ax + wx] = False
            _mask_boxes(bx, mask, cs, hx, hz, y0 - slab, y0)
        if kind == "house":
            walls = []
            _bsp(rng, 0, nx, 0, nz, 2 if cs >= 2 else 3, walls, 0, rng.uniform(0.05, 0.4))
            for axis, at, a0, a1 in walls:
                if bx.n() > k_max - 8 * (storeys - s):
                    break
                nd = 1 if a1 - a0 < 4 or rng.random() < 0.5 else 2
                doors = set(int(x) for x in rng.integers(a0, a1, nd))
                if axis == 0:
                    _wall(bx, rng, 0, at * cs - hz, a0, a1, y0, hs, cs, -hx, doors)
                else:
                    _wall(bx, rng, 1, at * cs - hx, a0, a1, y0, hs, cs, -hz, doors)
            _clutter(bx, rng, int(rng.integers(0, 10)), hx, hz, y0, hs, 0.7, k_max - 6 * (storeys - 1 - s))
    if kind == "maze":
        n_w = int(rng.uniform(0.25, 0.9) * (nx + nz))
        full = rng.random() < 0.25
        for _ in range(n_w):
            if bx.n() > k_max - 6:
                break
            axis = int(rng.integers(0, 2))
            n_run, n_at = (nx, nz) if axis == 0 else (nz, nx)
            ln = int(rng.integers(1, max(2, n_run // 2)))
            a0 = int(rng.integers(0, n_run - ln + 1))
            at = int(rng.integers(1, n_at))
            wh = None if (full and rng.random() < 0.3) else rng.uniform(1.4, min(3.4, hs - 1.0))
            doors = set() if wh is not None or ln < 3 else {int(rng.integers(a0, a0 + ln))}
            _wall(bx, rng, axis, at * cs - (hz if axis == 0 else hx), a0, a0 + ln, 0.0, hs, cs, -(hx if axis == 0 else hz), doors, wh)
        _clutter(bx, rng, int(rng.integers(0, 12)), hx, hz, 0.0, hs, 1.0, k_max)
    elif kind == "room":
        dens = rng.choice([0.0, 0.004, 0.012, 0.03])
        _clutter(bx, rng, int(min(60, dens * L * W + rng.integers(0, 3))), hx, hz, 0.0, hs, min(1.0, 0.25 + max(L, W) / 30.0), k_max)
    elif kind == "open":
        _clutter(bx, rng, int(rng.integers(4, 50)), hx, hz, 0.0, hs, rng.uniform(1.0, 2.5), k_max - 12)
        for _ in range(int(rng.integers(0, 4))):          # mezzanines and gantries
            sx, sz = rng.uniform(3.0, 0.6 * 2 * hx), rng.uniform(3.0, 0.6 * 2 * hz)
            cx, cz = rng.uniform(-hx, hx), rng.uniform(-hz, hz)
            y = rng.uniform(2.5, hs - 2.0)
            bx.add(max(cx - sx / 2, -hx), y, max(cz - sz / 2, -hz), min(cx + sx / 2, hx), y + 0.3, min(cz + sz / 2, hz))
    elif kind == "outdoor":
        for _ in range(int(rng.integers(0, 14))):
            cx, cz = rng.uniform(-hx, hx), rng.uniform(-hz, hz)
            if rng.random() < 0.5:           # a building
                sx, sz, h = rng.uniform(3, 16), rng.uniform(3, 16), rng.uniform(2.5, 14)
                bx.add(cx - sx / 2, 0, cz - sz / 2, cx + sx / 2, h, cz + sz / 2)
            else:                            # a tree: trunk and crown
                h, r = rng.uniform(3, 10), rng.uniform(1.0, 3.5)
                bx.add(cx - 0.3, 0, cz - 0.3, cx + 0.3, h, cz + 0.3)
                bx.add(cx - r, h, cz - r, cx + r, h + 1.6 * r, cz + r)
    lo = np.array(bx.lo[:k_max], dtype=np.float32)
    hi = np.array(bx.hi[:k_max], dtype=np.float32)
    ys = np.array(ys, dtype=np.float32)
    return {"kind": kind, "half": np.array([hx, H if kind != "outdoor" else 14.0, hz], dtype=np.float32), "lo": lo, "hi": hi, "cs": cs, "nx": nx, "ny": len(ys), "nz": nz,
            "ys": ys, "tops": (ys[:-1] + ys[1:]) * 0.5}


def _seg_clear(a, b, lo, hi):
    """Segments a->b (M,3) against boxes lo/hi (K,3): True where the segment misses every box."""
    d = b - a
    ds = torch.where(d.abs() < 1e-8, torch.full_like(d, 1e-8), d)
    t1 = (lo.unsqueeze(0) - a.unsqueeze(1)) / ds.unsqueeze(1)
    t2 = (hi.unsqueeze(0) - a.unsqueeze(1)) / ds.unsqueeze(1)
    tmin = torch.minimum(t1, t2).amax(-1).clamp(min=0.0)
    tmax = torch.maximum(t1, t2).amin(-1).clamp(max=1.0)
    return ~(tmin <= tmax).any(-1)


def build_grid(lay, dev, n_spots=None, rng=None):
    """Adds the route grid to a generated layout: "P" (n,3) every cell's point, "ok" (n,) free, "nbr" (n,18) links
    (a missing link points at the cell itself), all as torch tensors on dev. n = nx*ny*nz, index (iy*nz+iz)*nx+ix."""
    nx, ny, nz, cs = lay["nx"], lay["ny"], lay["nz"], lay["cs"]
    hx, hz = nx * cs / 2, nz * cs / 2
    lo = torch.tensor(lay["lo"], device=dev) - GROW
    hi = torch.tensor(lay["hi"], device=dev) + GROW
    ix = torch.arange(nx, device=dev)
    iy = torch.arange(ny, device=dev)
    iz = torch.arange(nz, device=dev)
    IY, IZ, IX = torch.meshgrid(iy, iz, ix, indexing="ij")
    ysv = torch.tensor(lay["ys"], device=dev)
    P = torch.stack([(IX + 0.5) * cs - hx, ysv[IY], (IZ + 0.5) * cs - hz], -1).reshape(-1, 3)
    n = P.shape[0]
    ok = ~((P.unsqueeze(1) >= lo.unsqueeze(0)) & (P.unsqueeze(1) <= hi.unsqueeze(0))).all(-1).any(-1)
    self_i = torch.arange(n, device=dev)
    nbr = self_i.unsqueeze(-1).repeat(1, DEG)
    IXf, IYf, IZf = IX.reshape(-1), IY.reshape(-1), IZ.reshape(-1)
    for k, (sx, sy, sz) in enumerate(STEPS):
        jx, jy, jz = IXf + sx, IYf + sy, IZf + sz
        inb = (jx >= 0) & (jx < nx) & (jy >= 0) & (jy < ny) & (jz >= 0) & (jz < nz)
        j = ((jy.clamp(0, ny - 1) * nz + jz.clamp(0, nz - 1)) * nx + jx.clamp(0, nx - 1))
        good = inb & ok & ok[j]
        good = good & _seg_clear(P, P[j], lo, hi)
        nbr[:, k] = torch.where(good, j, self_i)
        # ... and the same link seen from the other end.
        src = self_i[good]
        nbr[j[good], 9 + k] = src
    lay["P"], lay["ok"], lay["nbr"] = P, ok, nbr
    return lay


def all_pairs(nbr, w):
    """Route lengths between every two cells of every layout: nbr (L,n,18) long, w (L,n,18) -> D (L,n,n)."""
    L, n, deg = nbr.shape
    dev = nbr.device
    D = torch.full((L, n, n), 1e9, device=dev)
    D.diagonal(dim1=1, dim2=2).fill_(0.0)
    li = torch.arange(L, device=dev).view(L, 1)
    for _ in range(4 * n):
        best = D
        for k in range(deg):
            best = torch.minimum(best, D[li, nbr[:, :, k]] + w[:, :, k:k + 1])
        changed = bool((best < D - 1e-4).any())
        D = best
        if not changed:
            break
    return D


def layout_from_export(g, dev):
    """A real venue (godot/export_arena.gd's "geo") in the generator's form; boxes may be rotated ("rot")."""
    t = lambda x: torch.tensor(x, dtype=torch.float32, device=dev)
    nav = g["nav"]
    P = t(nav["pos"])
    n = P.shape[0]
    self_i = torch.arange(n, device=dev)
    nbr = self_i.unsqueeze(-1).repeat(1, DEG)
    for i, row in enumerate(nav["links"]):
        if row:
            nbr[i, :len(row)] = torch.tensor(row, device=dev)
    grid = torch.full((int(nav["nx"]) * int(nav["ny"]) * int(nav["nz"]),), -1, dtype=torch.long, device=dev)
    grid[torch.tensor(nav["index"], device=dev)] = self_i
    out = {"kind": "venue", "half": np.array(g["half"], dtype=np.float32), "cs": float(nav["cell"]), "nx": int(nav["nx"]), "ny": int(nav["ny"]), "nz": int(nav["nz"]),
           "tops": np.array(nav["tops"], dtype=np.float32), "P": P, "nbr": nbr, "grid": grid, "ok": torch.ones(n, dtype=torch.bool, device=dev),
           "free": t(g["free"]), "cover": t(g["cover"]) if g["cover"] else t(g["free"][:1]), "spots": t(g["pickup_spots"][:16]).reshape(-1, 3),
           "pads": t([p["p"] for p in g["pads"]][:4]), "pad_yaw": t([p["yaw"] for p in g["pads"]][:4])}
    boxes = g["solid"] + g["thin"]
    out["bC"] = t([b["c"] for b in boxes])
    out["bH"] = t([b["size"] for b in boxes]) * 0.5
    out["bR"] = torch.stack([t([b["bx"] for b in boxes]), t([b["by"] for b in boxes]), t([b["bz"] for b in boxes])], -1)
    out["n_solid"] = len(g["solid"])          # rays see only these (the thin ones can be bumped into, not seen)
    if g["hazard_boxes"]:
        out["hub"] = t(g["hazard_hub"])
        out["arm_h"] = t(g["hazard_boxes"][0]["size"]) * 0.5
        out["arm_rate"] = float(g["hazard_rate"])
    return out


def finish_layouts(lays, dev, rng):
    """Route grids, free cells, cover, pads and pickup spots for freshly generated layouts (in place).
    Returns the stacked all-pairs table (L, n_max, n_max) for them."""
    L = len(lays)
    for lay in lays:
        build_grid(lay, dev)
    n_max = max(l["P"].shape[0] for l in lays)
    nbr = torch.arange(n_max, device=dev).view(1, n_max, 1).repeat(L, 1, DEG)
    P = torch.full((L, n_max, 3), 1e6, device=dev)
    for i, lay in enumerate(lays):
        n = lay["P"].shape[0]
        nbr[i, :n] = lay["nbr"]
        P[i, :n] = lay["P"]
    li = torch.arange(L, device=dev).view(L, 1, 1)
    w = torch.where(nbr != torch.arange(n_max, device=dev).view(1, n_max, 1), (P[li, nbr] - P.unsqueeze(2)).norm(dim=-1), torch.full((L, n_max, DEG), 1e9, device=dev))
    D = all_pairs(nbr, w)
    for i, lay in enumerate(lays):
        n = lay["P"].shape[0]
        nx, ny, nz, cs = lay["nx"], lay["ny"], lay["nz"], lay["cs"]
        reach = (D[i, :n, :n] < 1e8) & lay["ok"].unsqueeze(0) & lay["ok"].unsqueeze(1)
        size = reach.sum(-1)
        main = reach[size.argmax()]                       # the biggest connected part is the arena; the rest is sealed off
        if int(main.sum()) < 2:
            main = lay["ok"].clone()
            if int(main.sum()) < 2:
                main[:] = True
        lay["ok"] = main
        idx = main.nonzero().squeeze(-1)
        grid = torch.full((n,), -1, dtype=torch.long, device=dev)
        grid[idx] = idx
        lay["grid"] = grid
        Pm = lay["P"]
        lay["free"] = Pm[idx]
        # Cover: free cells with something solid beside them on the level.
        ixs, izs, iys = idx % nx, (idx // nx) % nz, idx // (nx * nz)
        cov = torch.zeros_like(idx, dtype=torch.bool)
        for sx, sz, kk in ((1, 0, 0), (-1, 0, 9), (0, 1, 2), (0, -1, 11)):
            jx, jz = ixs + sx, izs + sz
            inb = (jx >= 0) & (jx < nx) & (jz >= 0) & (jz < nz)
            j = (iys * nz + jz.clamp(0, nz - 1)) * nx + jx.clamp(0, nx - 1)
            cov = cov | (inb & (~main[j] | (lay["nbr"][idx, kk] != j)))          # a blocked cell or a wall between
        lay["cover"] = Pm[idx[cov]] if bool(cov.any()) else Pm[idx[:1]]
        # Pads: four free cells far from each other, a metre and a half over whatever floor is under them.
        fr = lay["free"]
        pick = [int(rng.integers(0, fr.shape[0]))]
        far = torch.full((fr.shape[0],), 1e9, device=dev)
        for _ in range(3):
            far = torch.minimum(far, (fr - fr[pick[-1]]).norm(dim=-1) + torch.rand(fr.shape[0], device=dev) * 2.0)
            pick.append(int(far.argmax()))
        pads = fr[torch.tensor(pick, device=dev)].clone()
        lay["pads"] = pads
        lay["pad_yaw"] = torch.atan2(pads[:, 0], pads[:, 2])            # facing the middle
        ns = int(rng.choice([0, 2, 4, 6, 10, 16], p=[0.15, 0.1, 0.25, 0.2, 0.15, 0.15]))
        ns = min(ns, fr.shape[0])
        lay["spots"] = fr[torch.randperm(fr.shape[0], device=dev)[:ns]].clone() if ns else torch.zeros(0, 3, device=dev)
        c = (torch.tensor(lay["lo"], device=dev) + torch.tensor(lay["hi"], device=dev)) * 0.5
        lay["bC"], lay["bH"] = c, (torch.tensor(lay["hi"], device=dev) - torch.tensor(lay["lo"], device=dev)) * 0.5
        lay["n_solid"] = c.shape[0]
        # Cells outside the arena can never be "the nearest route point".
        P[i, :n] = torch.where(main.unsqueeze(-1), Pm, torch.full_like(Pm, 1e6))
        lay["P"] = P[i, :n].clone()
    return D


if __name__ == "__main__":
    import sys
    import time
    rng = np.random.default_rng(int(sys.argv[1]) if len(sys.argv) > 1 else 0)
    t0 = time.time()
    lays = [gen_layout(rng) for _ in range(64)]
    D = finish_layouts(lays, "cuda", rng)
    print("64 layouts in %.1f s; D %s" % (time.time() - t0, tuple(D.shape)))
    for l in lays[:24]:
        print("%-8s half %5.1f %5.1f %5.1f cs %.2f cells %4d free %4d boxes %3d cover %3d spots %2d" % (l["kind"], *l["half"], l["cs"], l["P"].shape[0], l["free"].shape[0], l["lo"].shape[0], l["cover"].shape[0], l["spots"].shape[0]))
    if len(sys.argv) > 2:
        import matplotlib
        matplotlib.use("Agg")
        import matplotlib.pyplot as plt
        fig, axs = plt.subplots(4, 6, figsize=(24, 14))
        for ax, l in zip(axs.reshape(-1), lays):
            for lo, hi in zip(l["lo"][6:], l["hi"][6:]):
                ax.add_patch(plt.Rectangle((lo[0], lo[2]), hi[0] - lo[0], hi[2] - lo[2], color=plt.cm.viridis(min(1.0, lo[1] / max(l["half"][1], 1))), alpha=0.5))
            f = l["free"].cpu().numpy()
            ax.plot(f[:, 0], f[:, 2], ".", ms=1, color="gray")
            pd = l["pads"].cpu().numpy()
            ax.plot(pd[:, 0], pd[:, 2], "r^")
            ax.set_xlim(-l["half"][0] - 1, l["half"][0] + 1)
            ax.set_ylim(-l["half"][2] - 1, l["half"][2] + 1)
            ax.set_aspect("equal")
            ax.set_title("%s %dx%dx%.0f, %d boxes" % (l["kind"], 2 * l["half"][0], 2 * l["half"][2], l["half"][1], l["lo"].shape[0]))
        plt.savefig(sys.argv[2], dpi=60)

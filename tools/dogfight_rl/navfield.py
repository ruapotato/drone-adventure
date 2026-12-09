"""Shortest flying distances through a venue, for the simulator only (training aids, not a pilot input):
the scripted sim pilots follow them through doors and stair wells, and the early "close in on the
opponent" shaping measures distance along them instead of through walls.

Built once per venue from the exported nav cells (geo.free): cells are linked to their neighbours (one
step in x, z and the height layers) where the simulator's own ray between the two centres is clear,
then all-pairs distances by repeated relaxation on the GPU. Cached next to the checkpoints."""
import os
import torch


class NavField:
    def __init__(self, geo, free, dev, cache=""):
        self.dev = dev
        P = torch.tensor(free, dtype=torch.float32, device=dev)
        self.P = P
        n = P.shape[0]
        xs = torch.unique(P[:, 0])
        ys = torch.unique(P[:, 1])
        zs = torch.unique(P[:, 2])
        self.x0, self.z0 = float(xs[0]), float(zs[0])
        self.step = float((xs[1] - xs[0])) if xs.numel() > 1 else 2.0
        self.ys = ys
        self.nx = int(round((float(xs[-1]) - self.x0) / self.step)) + 1
        self.nz = int(round((float(zs[-1]) - self.z0) / self.step)) + 1
        self.ny = ys.numel()
        ix = torch.round((P[:, 0] - self.x0) / self.step).long()
        iz = torch.round((P[:, 2] - self.z0) / self.step).long()
        iy = torch.searchsorted(ys, P[:, 1].contiguous()).clamp(max=self.ny - 1)
        grid = torch.full((self.nx, self.ny, self.nz), -1, dtype=torch.long, device=dev)
        grid[ix, iy, iz] = torch.arange(n, device=dev)
        # Neighbours: the 26 around, where both cells are free and the straight line between them is clear.
        offs = [(a, b, c) for a in (-1, 0, 1) for b in (-1, 0, 1) for c in (-1, 0, 1) if (a, b, c) != (0, 0, 0)]
        nbr = torch.full((n, len(offs)), -1, dtype=torch.long, device=dev)
        for k, (a, b, c) in enumerate(offs):
            jx, jy, jz = ix + a, iy + b, iz + c
            ok = (jx >= 0) & (jx < self.nx) & (jy >= 0) & (jy < self.ny) & (jz >= 0) & (jz < self.nz)
            j = torch.where(ok, grid[jx.clamp(0, self.nx - 1), jy.clamp(0, self.ny - 1), jz.clamp(0, self.nz - 1)], torch.full_like(ix, -1))
            nbr[:, k] = j
        src = torch.arange(n, device=dev).unsqueeze(-1).expand_as(nbr)
        valid = nbr >= 0
        a_, b_ = P[src[valid]], P[nbr[valid]]
        dv = b_ - a_
        dn = dv.norm(dim=-1)
        clear = geo.raycast(a_, dv / dn.unsqueeze(-1), dn) >= dn - 1e-3
        w = torch.full(nbr.shape, 1e9, device=dev)
        w[valid] = torch.where(clear, dn, torch.full_like(dn, 1e9))
        nbr = torch.where(w < 1e8, nbr, src)                 # a blocked link points back at the cell itself
        self.nbr, self.w = nbr, w
        path = os.path.join(cache, "navfield_%d.pt" % n) if cache else ""
        if path and os.path.exists(path):
            self.D = torch.load(path, map_location=dev)
        else:
            D = torch.full((n, n), 1e9, device=dev)
            D.fill_diagonal_(0.0)
            for it in range(400):
                best = D
                for k in range(nbr.shape[1]):                # D[i, t] = min over links (i -> j) of w + D[j, t]
                    best = torch.minimum(best, D[nbr[:, k]] + w[:, k:k + 1])
                changed = (best < D - 1e-4).any().item()
                D = best
                if not changed:
                    break
            self.D = D
            if path:
                torch.save(D, path)
        self.reach = (self.D[0] < 1e8).float().mean().item()
        # Any grid cell -> the nearest free cell (for positions inside furniture or between layers).
        gx = torch.arange(self.nx, device=dev) * self.step + self.x0
        gz = torch.arange(self.nz, device=dev) * self.step + self.z0
        G = torch.stack(torch.meshgrid(gx, ys, gz, indexing="ij"), -1).reshape(-1, 3)
        near = torch.zeros(G.shape[0], dtype=torch.long, device=dev)
        for i in range(0, G.shape[0], 2048):
            near[i:i + 2048] = ((G[i:i + 2048].unsqueeze(1) - P.unsqueeze(0)) ** 2).sum(-1).argmin(-1)
        self.near = near.view(self.nx, self.ny, self.nz)

    def cell(self, p):
        ix = torch.round((p[:, 0] - self.x0) / self.step).long().clamp(0, self.nx - 1)
        iz = torch.round((p[:, 2] - self.z0) / self.step).long().clamp(0, self.nz - 1)
        iy = (p[:, 1:2] - self.ys.unsqueeze(0)).abs().argmin(-1)
        return self.near[ix, iy, iz]

    def dist(self, a, b):
        """Flying distance between positions a and b (N,3), metres (straight-line inside one cell)."""
        ca, cb = self.cell(a), self.cell(b)
        d = self.D[ca, cb]
        return torch.where((ca == cb) | (d > 1e8), (a - b).norm(dim=-1), d)

    def toward(self, a, b):
        """Unit vectors (N,3): the way to fly from a to reach b (the next cell on the shortest route)."""
        ca, cb = self.cell(a), self.cell(b)
        nb = self.nbr[ca]                                                   # (N, 26)
        cost = self.D[nb, cb.unsqueeze(-1)] + self.w[ca]
        k = cost.argmin(-1)
        nxt = nb[torch.arange(a.shape[0], device=a.device), k]
        direct = (ca == cb) | (cost.min(-1).values > 1e8)
        tgt = torch.where(direct.unsqueeze(-1), b, self.P[nxt])
        v = tgt - a
        return v / v.norm(dim=-1, keepdim=True).clamp(min=1e-6)

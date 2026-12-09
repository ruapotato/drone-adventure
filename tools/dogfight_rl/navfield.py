"""Shortest flying routes through a venue, on the game's own route graph (nav.gd's AStar3D, as exported):
the pilot's "which way to the last sighting / to that pickup" inputs, the scripted sim pilots' path
following, and the early "close in" shaping all read it. In the game net_pilot.gd asks the same graph
(AStar3D) for the same thing.

All-pairs distances by repeated relaxation on the GPU, cached next to the checkpoints."""
import os
import torch


class NavField:
    def __init__(self, geo, g, dev, cache=""):
        self.dev = dev
        nav = g["nav"]
        P = torch.tensor(nav["pos"], dtype=torch.float32, device=dev)
        self.P = P
        n = P.shape[0]
        deg = max(len(r) for r in nav["links"])
        nbr = torch.arange(n, device=dev).unsqueeze(-1).repeat(1, deg)          # padding links point at the cell itself
        w = torch.full((n, deg), 1e9, device=dev)
        for i, row in enumerate(nav["links"]):
            if row:
                nbr[i, :len(row)] = torch.tensor(row, device=dev)
        real = nbr != torch.arange(n, device=dev).unsqueeze(-1)
        w = torch.where(real, (P[nbr] - P.unsqueeze(1)).norm(dim=-1), w)
        self.nbr, self.w = nbr, w
        path = os.path.join(cache, "navfield_%d_%d.pt" % (n, int(real.sum().item()))) if cache else ""
        if path and os.path.exists(path):
            self.D = torch.load(path, map_location=dev)
        else:
            D = torch.full((n, n), 1e9, device=dev)
            D.fill_diagonal_(0.0)
            for it in range(600):
                best = D
                for k in range(deg):                          # D[i, t] = min over links (i -> j) of w + D[j, t]
                    best = torch.minimum(best, D[nbr[:, k]] + w[:, k:k + 1])
                changed = (best < D - 1e-4).any().item()
                D = best
                if not changed:
                    break
            self.D = D
            if path:
                torch.save(D, path)
        self.reach = (self.D[0] < 1e8).float().mean().item()
        # nav.gd's cell_of() and nearest(): the grid cell a position is in, or the closest route point if that cell is blocked.
        self.cellsize = float(nav["cell"])
        self.nx, self.ny, self.nz = int(nav["nx"]), int(nav["ny"]), int(nav["nz"])
        self.hx, self.hz = self.nx * self.cellsize * 0.5, self.nz * self.cellsize * 0.5
        self.tops = torch.tensor(nav["tops"], dtype=torch.float32, device=dev)
        grid = torch.full((self.nx * self.ny * self.nz,), -1, dtype=torch.long, device=dev)
        grid[torch.tensor(nav["index"], device=dev)] = torch.arange(n, device=dev)
        self.grid = grid

    def cell(self, p):
        ix = torch.floor((p[:, 0] + self.hx) / self.cellsize).long().clamp(0, self.nx - 1)
        iz = torch.floor((p[:, 2] + self.hz) / self.cellsize).long().clamp(0, self.nz - 1)
        iy = (p[:, 1:2] >= self.tops[:self.ny - 1].unsqueeze(0)).long().cumprod(-1).sum(-1)
        c = self.grid[(iy * self.nz + iz) * self.nx + ix]
        bad = c < 0
        if bad.any():
            c = c.clone()
            c[bad] = ((p[bad].unsqueeze(1) - self.P.unsqueeze(0)) ** 2).sum(-1).argmin(-1)
        return c

    def dist(self, a, b):
        """Route length between positions a and b (N,3), metres (straight-line inside one cell)."""
        return self.route(a, b)[1]

    def toward(self, a, b):
        return self.route(a, b)[0]

    def route(self, a, b):
        """(unit vectors (N,3): the way to fly from a towards b, i.e. to the next point of the shortest
        route; route length (N,)). In one cell, or with no route, straight at b."""
        ca, cb = self.cell(a), self.cell(b)
        nb = self.nbr[ca]
        cost = self.D[nb, cb.unsqueeze(-1)] + self.w[ca]
        k = cost.argmin(-1)
        nxt = nb[torch.arange(a.shape[0], device=a.device), k]
        d = self.D[ca, cb]
        direct = (ca == cb) | (d > 1e8)
        tgt = torch.where(direct.unsqueeze(-1), b, self.P[nxt])
        v = tgt - a
        return v / v.norm(dim=-1, keepdim=True).clamp(min=1e-6), torch.where(direct, (a - b).norm(dim=-1), d)

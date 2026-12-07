#!/usr/bin/env python3
"""Sutherlin, Oregon from OpenStreetMap -> features/town/osm/sutherlin_osm.gd.

Map data (c) OpenStreetMap contributors, ODbL 1.0
(https://www.openstreetmap.org/copyright).

Input:  raw/sutherlin_map.osm.gz   the OSM API extract (map?bbox=-123.328,43.380,-123.298,43.402)
        <grids>/g2_height.bin, g2_d_river.bin  the game's terrain surface on a 2 m grid
                                     (x -1600..1600, z 96..1248; float32, row = z)
Output: sutherlin_osm.json           every street, building, area and named point of the
                                     extract in local metres (x east, y north) around
                                     Central Ave x State St (the cache other tools read)
        sutherlin_osm.gd             the town as plain GDScript constants, in Sutherlin
                                     Main Street's frame (town_layout.gd: u along Central
                                     Ave toward the east, v toward the north, metres)

The real town is kept at 1:1. One rigid transform (a rotation and a move, no
scaling, no mirroring) puts it on the terrain's Sutherlin basin
(features/terrain/build_umpqua_surface.gd BASIN_*): all of Central Avenue from
Taylor St to the extract's east edge, about 400 m south and 260 m north of it.
Central Avenue between State St and Umpqua St becomes the Main Street POI.
Streets and buildings the game terrain can't take (near water, on the
basin's sloped rim, around the cave mouth and the vineyard) are trimmed, and
only the street network connected to downtown is kept.

Usage: python3 -I osm_convert.py <grids dir> [<preview.png>]
"""
import gzip, json, math, os, sys, collections
import xml.etree.ElementTree as ET

HERE = os.path.dirname(os.path.abspath(__file__))
RAW = os.path.join(HERE, "raw", "sutherlin_map.osm.gz")

# --- The transform -------------------------------------------------------------------
# Town frame = Main Street's frame: origin on Central Ave's centreline, U_MS metres
# east of the State St crossing (the middle of the State-Umpqua block), u along
# Central Ave (east), v north. World = O + Basis(UP, YAW) * (u, 0, -v).
U_MS = 70.65
THETA_DEG = float(os.environ.get("OSM_THETA", "13"))    # real north -> game: turned this far clockwise
STATE_XZ = (float(os.environ.get("OSM_TX", "-40")), float(os.environ.get("OSM_TZ", "520")))  # Central x State in the game
ALPHA_DEG = 12.96                 # Central Ave's bearing north of east (fitted, checked in main())
YAW_DEG = ALPHA_DEG - THETA_DEG   # Main Street's yaw (town +u -> world (cos, -sin))
O_XZ = (STATE_XZ[0] + U_MS * math.cos(math.radians(YAW_DEG)), STATE_XZ[1] - U_MS * math.sin(math.radians(YAW_DEG)))
# The window kept (town frame); everything outside is dropped before the terrain test.
WIN = (-1330.0, 1250.0, -400.0, 262.0)   # u0, u1, v0, v1 (the terrain's Sutherlin basin)

# --- Terrain rules ---------------------------------------------------------------------
STREET_WATER = 13.0               # street centreline >= this from the water's edge
BUILD_WATER = 14.2                # every footprint corner (+ yard) >= this
STREET_SLOPE = 0.16
BUILD_SLOPE = 0.18
# Keep clear of other features' spots (world x, z, r): West Hollow relay tower,
# hive shaft, the cave landmark, the trestle, spawn, the log cabin features/cabins
# puts at (-329, 156) (its plinth is 15.2 m square).
EXCL = [(-226, 98, 16), (-300, -80, 14), (-500, 250, 190), (-520, 40, 60), (-13.5, 43.2, 60), (-329, 156, 15),
        (250, 375, 16), (384, 164, 150)]   # + the radio tower (exploration landmark), the vineyard

# --- Street styles ------------------------------------------------------------------------
HW_OF = {"primary": (5.0, 2.5), "secondary": (4.0, 2.0), "tertiary": (3.5, 1.7)}
HW_DEFAULT = (3.5, 1.7)
MS_HALF = (46.0, 27.0)            # Main Street site half extents (main_street.gd HALF)
MS_KEEP = (52.0, 30.0)            # no building inside this (shops, tower, elevator, office)

GRID = None


def load_grids(d):
    import numpy as np
    NX, NZ, X0, Z0 = 1600, 576, -1600, 96
    H = np.fromfile(os.path.join(d, "g2_height.bin"), dtype=np.float32).reshape(NZ, NX)
    DR = np.fromfile(os.path.join(d, "g2_d_river.bin"), dtype=np.float32).reshape(NZ, NX)
    wd = np.where(H < -47.95, 0.0, np.maximum(DR - 12.0, 0.0))
    # Slope of the ground smoothed over ~16 m (hills, not the little swells).
    p = np.pad(H, 4, mode="edge")
    acc = np.zeros_like(H)
    for dz in range(9):
        for dx in range(9):
            acc += p[dz:dz + NZ, dx:dx + NX]
    hs = acc / 81.0
    gz, gx = np.gradient(hs, 2.0)
    slb = np.hypot(gx, gz)
    dry = H > -47.95
    west = np.zeros((NZ, NX), dtype=bool)
    q = collections.deque([(int(STATE_XZ[1] - Z0) // 2, int(STATE_XZ[0] - X0) // 2)])
    west[q[0]] = True
    while q:
        k, i = q.popleft()
        for dk, di in ((1, 0), (-1, 0), (0, 1), (0, -1)):
            a, b = k + dk, i + di
            if 0 <= a < NZ and 0 <= b < NX and dry[a, b] and not west[a, b]:
                west[a, b] = True
                q.append((a, b))
    return {"NX": NX, "NZ": NZ, "X0": X0, "Z0": Z0, "H": H, "wd": wd, "slope": slb, "west": west}


def gsample(name, x, z):
    g = GRID
    i = min(max(int((x - g["X0"]) / 2), 0), g["NX"] - 1)
    k = min(max(int((z - g["Z0"]) / 2), 0), g["NZ"] - 1)
    return float(g[name][k, i])


def world(u, v):
    c, s = math.cos(math.radians(YAW_DEG)), math.sin(math.radians(YAW_DEG))
    # Basis(UP, yaw) * (u, 0, -v): x = c*u + s*(-v), z = -s*u + c*(-v)
    return (O_XZ[0] + c * u - s * v, O_XZ[1] - s * u - c * v)


def usable(u, v, water, slope):
    x, z = world(u, v)
    if not GRID["west"][min(max(int((z - GRID["Z0"]) / 2), 0), GRID["NZ"] - 1), min(max(int((x - GRID["X0"]) / 2), 0), GRID["NX"] - 1)]:
        return False
    if gsample("wd", x, z) < water or gsample("slope", x, z) > slope:
        return False
    for ex, ez, r in EXCL:
        if (x - ex) ** 2 + (z - ez) ** 2 < r * r:
            return False
    return True


# =====================================================================================
# OSM -> local metres
# =====================================================================================

def parse(path):
    root = ET.parse(gzip.open(path)).getroot()
    nodes, ntags, ways = {}, {}, []
    for n in root.iter("node"):
        nodes[n.get("id")] = (float(n.get("lat")), float(n.get("lon")))
        tg = {x.get("k"): x.get("v") for x in n.findall("tag")}
        if tg:
            ntags[n.get("id")] = tg
    for w in root.iter("way"):
        tg = {x.get("k"): x.get("v") for x in w.findall("tag")}
        ways.append((w.get("id"), [x.get("ref") for x in w.findall("nd")], tg))
    return nodes, ntags, ways


HW = {"primary", "secondary", "tertiary", "residential", "unclassified", "service", "living_street",
      "primary_link", "secondary_link", "tertiary_link"}


def to_local(nodes, ntags, ways):
    def ids_of(pred):
        s = set()
        for _, nds, tg in ways:
            if "highway" in tg and pred(tg.get("name", "")):
                s.update(nds)
        return s
    cand = ids_of(lambda n: "State Street" in n) & ids_of(lambda n: "Central Avenue" in n)
    lat0, lon0 = nodes[sorted(cand)[0]]
    kx = 111320.0 * math.cos(math.radians(lat0))
    ky = 110574.0

    def xy(nid):
        la, lo = nodes[nid]
        return [round((lo - lon0) * kx, 2), round((la - lat0) * ky, 2)]
    out = {"source": "OpenStreetMap, api.openstreetmap.org/api/0.6/map?bbox=-123.328,43.380,-123.298,43.402",
           "license": "ODbL 1.0", "attribution": "Map data (c) OpenStreetMap contributors",
           "origin_latlon": [lat0, lon0], "origin": "Central Ave x State St", "frame": "metres, x east, y north",
           "streets": [], "buildings": [], "areas": [], "points": []}
    for wid, nds, tg in ways:
        nds = [n for n in nds if n in nodes]
        if len(nds) < 2:
            continue
        pts = [xy(n) for n in nds]
        h = tg.get("highway")
        if h in HW:
            out["streets"].append({"osm": int(wid), "name": tg.get("name", ""), "hw": h, "service": tg.get("service", ""),
                                   "lanes": tg.get("lanes", ""), "width": tg.get("width", ""),
                                   "nodes": [int(n) for n in nds], "pts": pts})
        elif "building" in tg:
            out["buildings"].append({"osm": int(wid), "b": tg["building"], "name": tg.get("name", ""),
                                     "amenity": tg.get("amenity", ""), "shop": tg.get("shop", ""),
                                     "levels": tg.get("building:levels", ""), "pts": pts})
        elif any(k in tg for k in ("amenity", "leisure", "landuse", "man_made", "waterway")):
            kind = tg.get("amenity") or tg.get("leisure") or tg.get("man_made") or tg.get("waterway") or ("landuse=" + tg.get("landuse", ""))
            out["areas"].append({"osm": int(wid), "kind": kind, "name": tg.get("name", ""), "sport": tg.get("sport", ""), "pts": pts})
    for nid, tg in ntags.items():
        if any(k in tg for k in ("amenity", "leisure", "man_made", "shop", "office", "tourism", "historic")) and nid in nodes:
            kind = tg.get("amenity") or tg.get("leisure") or tg.get("man_made") or ("shop=" + tg["shop"] if "shop" in tg else "") or ("office=" + tg.get("office", ""))
            out["points"].append({"osm": int(nid), "kind": kind, "name": tg.get("name", ""), "p": xy(nid)})
    return out


# =====================================================================================
# Geometry helpers
# =====================================================================================

def central_alpha(local):
    pts = []
    for s in local["streets"]:
        if "Central Avenue" in s["name"]:
            pts += [p for p in s["pts"] if -160 < p[0] < 200]
    n = len(pts)
    mx = sum(p[0] for p in pts) / n
    my = sum(p[1] for p in pts) / n
    sxy = sum((p[0] - mx) * (p[1] - my) for p in pts)
    sxx = sum((p[0] - mx) ** 2 for p in pts)
    return math.atan2(sxy, sxx)


def to_town(p, alpha):
    c, s = math.cos(alpha), math.sin(alpha)
    return (p[0] * c + p[1] * s - U_MS, -p[0] * s + p[1] * c)


def dist_seg(p, a, b):
    ax, ay = b[0] - a[0], b[1] - a[1]
    l2 = ax * ax + ay * ay
    t = 0.0 if l2 < 1e-9 else max(0.0, min(1.0, ((p[0] - a[0]) * ax + (p[1] - a[1]) * ay) / l2))
    q = (a[0] + ax * t, a[1] + ay * t)
    return math.hypot(p[0] - q[0], p[1] - q[1]), t, q


def plen(pts):
    return sum(math.dist(a, b) for a, b in zip(pts, pts[1:]))


def resample(pts, step):
    out = [pts[0]]
    acc = 0.0
    for a, b in zip(pts, pts[1:]):
        L = math.dist(a, b)
        if L < 1e-6:
            continue
        t = step - acc
        while t <= L:
            out.append((a[0] + (b[0] - a[0]) * t / L, a[1] + (b[1] - a[1]) * t / L))
            t += step
        acc = L - (t - step)
    if math.dist(out[-1], pts[-1]) > 0.3:
        out.append(pts[-1])
    return out


def simplify(pts, tol=0.35):
    if len(pts) < 3:
        return list(pts)
    a, b = pts[0], pts[-1]
    best, bi = -1.0, 0
    for i in range(1, len(pts) - 1):
        d = dist_seg(pts[i], a, b)[0]
        if d > best:
            best, bi = d, i
    if best <= tol:
        return [a, b]
    return simplify(pts[:bi + 1], tol)[:-1] + simplify(pts[bi:], tol)


def convex_hull(pts):
    pts = sorted(set((round(p[0], 3), round(p[1], 3)) for p in pts))
    if len(pts) < 3:
        return pts

    def cross(o, a, b):
        return (a[0] - o[0]) * (b[1] - o[1]) - (a[1] - o[1]) * (b[0] - o[0])
    lo, up = [], []
    for p in pts:
        while len(lo) >= 2 and cross(lo[-2], lo[-1], p) <= 0:
            lo.pop()
        lo.append(p)
    for p in reversed(pts):
        while len(up) >= 2 and cross(up[-2], up[-1], p) <= 0:
            up.pop()
        up.append(p)
    return lo[:-1] + up[:-1]


def obb(pts):
    """Minimum-area oriented rectangle: (cu, cv, angle of the long... first axis, ext0, ext1)."""
    h = convex_hull(pts)
    best = None
    for i in range(len(h)):
        a, b = h[i], h[(i + 1) % len(h)]
        ang = math.atan2(b[1] - a[1], b[0] - a[0])
        c, s = math.cos(ang), math.sin(ang)
        xs = [p[0] * c + p[1] * s for p in h]
        ys = [-p[0] * s + p[1] * c for p in h]
        area = (max(xs) - min(xs)) * (max(ys) - min(ys))
        if best is None or area < best[0]:
            mx, my = (max(xs) + min(xs)) * 0.5, (max(ys) + min(ys)) * 0.5
            best = (area, mx * c - my * s, mx * s + my * c, ang, max(xs) - min(xs), max(ys) - min(ys))
    return best[1:]


def poly_area(pts):
    return abs(sum(a[0] * b[1] - b[0] * a[1] for a, b in zip(pts, pts[1:] + pts[:1]))) * 0.5


def rect_corners(cu, cv, ang, hw, hd):
    c, s = math.cos(ang), math.sin(ang)
    return [(cu + c * x - s * y, cv + s * x + c * y) for x, y in ((-hw, -hd), (hw, -hd), (hw, hd), (-hw, hd))]


def rects_overlap(a, b):
    """Separating axis test for two convex quads."""
    for poly in (a, b):
        for i in range(4):
            p, q = poly[i], poly[(i + 1) % 4]
            nx, ny = q[1] - p[1], p[0] - q[0]
            pa = [nx * x + ny * y for x, y in a]
            pb = [nx * x + ny * y for x, y in b]
            if max(pa) < min(pb) or max(pb) < min(pa):
                return False
    return True


# =====================================================================================
# Streets
# =====================================================================================

def _num(v):
    """An OSM number tag ("3", "7.5 m", "") -> float (0 if absent)."""
    try:
        return float(str(v).split()[0].replace(",", "."))
    except (ValueError, IndexError):
        return 0.0


def short_name(n):
    rep = [("Avenue", "Ave"), ("Street", "St"), ("Drive", "Dr"), ("Lane", "Ln"), ("Court", "Ct"), ("Terrace", "Ter"),
           ("Road", "Rd"), ("Boulevard", "Blvd")]
    for a, b in [("North ", "N "), ("South ", "S "), ("East ", "E "), ("West ", "W "), ("Northeast ", "NE "),
                 ("Southeast ", "SE "), ("Southwest ", "SW "), ("Northwest ", "NW ")]:
        if n.startswith(a):
            n = b + n[len(a):]
    for a, b in rep:
        if n.endswith(" " + a):
            n = n[:-len(a)] + b
    return n


def base_name(n):
    """'North State Street' and 'South State Street' are one street."""
    for p in ("North ", "South ", "East ", "West ", "Northeast ", "Southeast ", "Southwest ", "Northwest "):
        if n.startswith(p):
            return n[len(p):]
    return n


def build_streets(local, alpha, log):
    # 1. Ways -> town frame, intersection nodes.
    ways = []
    use = collections.Counter()
    for s in local["streets"]:
        if s["hw"] == "service" or s["hw"].endswith("_link"):
            continue
        if not s["name"]:
            continue
        pts = [to_town(p, alpha) for p in s["pts"]]
        if all(not (WIN[0] - 40 < p[0] < WIN[1] + 40 and WIN[2] - 40 < p[1] < WIN[3] + 40) for p in pts):
            continue
        ways.append({"osm": s["osm"], "name": s["name"], "hw": s["hw"], "nodes": s["nodes"], "pts": pts,
                     "lanes": _num(s.get("lanes", "")), "width": _num(s.get("width", ""))})
        for n in s["nodes"]:
            use[n] += 1
    npos = {}
    for w in ways:
        for n, p in zip(w["nodes"], w["pts"]):
            npos[n] = p
    # 2. Edges between intersections (and way ends).
    edges = []
    for w in ways:
        cur_n = [w["nodes"][0]]
        cur_p = [w["pts"][0]]
        for k in range(1, len(w["nodes"])):
            cur_n.append(w["nodes"][k])
            cur_p.append(w["pts"][k])
            if use[w["nodes"][k]] > 1 or k == len(w["nodes"]) - 1:
                edges.append({"name": w["name"], "hw": w["hw"], "a": cur_n[0], "b": cur_n[-1], "pts": cur_p, "osm": w["osm"],
                              "lanes": w["lanes"], "width": w["width"]})
                cur_n = [w["nodes"][k]]
                cur_p = [w["pts"][k]]
    # 3. Terrain / window / Main Street trimming: split each edge into usable runs.
    out = []
    nid = [-1]

    def new_node(p):
        nid[0] -= 1
        npos[nid[0]] = p
        return nid[0]
    for e in edges:
        rs = resample(e["pts"], 1.0)
        ok = []
        soft = []
        for p in rs:
            inside = WIN[0] <= p[0] <= WIN[1] and WIN[2] <= p[1] <= WIN[3]
            in_ms = abs(p[0]) < MS_HALF[0] and abs(p[1]) < MS_HALF[1] + 2.0
            hard_ok = inside and not in_ms and usable(p[0], p[1], STREET_WATER, 9.0)
            ok.append(hard_ok and usable(p[0], p[1], STREET_WATER, STREET_SLOPE))
            soft.append(hard_ok)
        # A short steep swell (< 26 m) between two good runs: the street rides over it.
        i = 0
        while i < len(ok):
            if not ok[i]:
                j = i
                while j < len(ok) and not ok[j]:
                    j += 1
                if i > 0 and j < len(ok) and j - i <= 26 and all(soft[i:j]):
                    for k in range(i, j):
                        ok[k] = True
                i = j
            else:
                i += 1
        runs = []
        start = None
        for i, f in enumerate(ok + [False]):
            if f and start is None:
                start = i
            if not f and start is not None:
                runs.append((start, i - 1))
                start = None
        for (i0, i1) in runs:
            if i1 - i0 < 6:
                continue
            seg = rs[i0:i1 + 1]
            a = e["a"] if i0 == 0 else None
            b = e["b"] if i1 == len(rs) - 1 else None
            # Ends cut at Main Street: snap onto Main Street's end line (Central Ave only).
            main_a = main_b = False
            if a is None and abs(abs(seg[0][0]) - MS_HALF[0]) < 1.6 and abs(seg[0][1]) < 3.0:
                seg[0] = (math.copysign(MS_HALF[0], seg[0][0]), 0.0)
                main_a = True
            if b is None and abs(abs(seg[-1][0]) - MS_HALF[0]) < 1.6 and abs(seg[-1][1]) < 3.0:
                seg[-1] = (math.copysign(MS_HALF[0], seg[-1][0]), 0.0)
                main_b = True
            out.append({"name": e["name"], "hw": e["hw"], "lanes": e["lanes"], "width": e["width"], "a": a if a is not None else new_node(seg[0]),
                        "b": b if b is not None else new_node(seg[-1]), "pts": simplify(seg, 0.25), "osm": e["osm"],
                        "main_a": main_a, "main_b": main_b, "cut_a": a is None, "cut_b": b is None})
    # 4. Keep the component connected to Main Street; drop short dead-end stubs.
    for _ in range(6):
        deg = collections.Counter()
        for e in out:
            deg[e["a"]] += 1
            deg[e["b"]] += 1
        keep = []
        for e in out:
            L = plen(e["pts"])
            dead_a = deg[e["a"]] == 1 and not e["main_a"]
            dead_b = deg[e["b"]] == 1 and not e["main_b"]
            if (dead_a or dead_b) and L < 30.0:
                continue
            keep.append(e)
        out = keep
    adj = collections.defaultdict(list)
    for i, e in enumerate(out):
        adj[e["a"]].append(i)
        adj[e["b"]].append(i)
    seen = set()
    stack = [i for i, e in enumerate(out) if e["main_a"] or e["main_b"]]
    while stack:
        i = stack.pop()
        if i in seen:
            continue
        seen.add(i)
        for n in (out[i]["a"], out[i]["b"]):
            stack += adj[n]
    dropped = [out[i]["name"] for i in range(len(out)) if i not in seen]
    if dropped:
        log.append("disconnected pieces dropped: %s" % sorted(set(dropped)))
    out = [out[i] for i in sorted(seen)]
    return out, npos


def chain_streets(edges, log):
    """Join edges into streets that run straight through intersections (same
    street name, or nearly straight on), so cross streets can T into them."""
    prio = {"primary": 0, "secondary": 1, "tertiary": 2, "residential": 3, "unclassified": 4, "living_street": 5}
    at = collections.defaultdict(list)
    for i, e in enumerate(edges):
        at[e["a"]].append(i)
        at[e["b"]].append(i)

    def end_dir(i, node):
        p = edges[i]["pts"]
        if edges[i]["a"] == node:
            q = resample(p, 1.0)
            o = q[min(8, len(q) - 1)]
            return (o[0] - p[0][0], o[1] - p[0][1])
        q = resample(list(reversed(p)), 1.0)
        o = q[min(8, len(q) - 1)]
        return (o[0] - p[-1][0], o[1] - p[-1][1])
    order = sorted(range(len(edges)), key=lambda i: (prio.get(edges[i]["hw"], 9), -plen(edges[i]["pts"])))
    used = set()
    through = set()          # nodes some street runs through
    streets = []
    for i0 in order:
        if i0 in used:
            continue
        used.add(i0)
        seq = [(i0, False)]

        def extend(node, last_i, forward):
            while True:
                if node in through or len(at[node]) < 2:
                    return node
                d0 = end_dir(last_i, node)
                l0 = math.hypot(*d0) or 1.0
                best = None
                for j in at[node]:
                    if j in used or j == last_i:
                        continue
                    if edges[j]["main_a"] and edges[j]["a"] == node or edges[j]["main_b"] and edges[j]["b"] == node:
                        continue
                    d1 = end_dir(j, node)
                    l1 = math.hypot(*d1) or 1.0
                    straight = -(d0[0] * d1[0] + d0[1] * d1[1]) / (l0 * l1)     # 1 = straight on
                    same = base_name(edges[j]["name"]) == base_name(edges[last_i]["name"])
                    if straight < (0.5 if same else 0.94):
                        continue
                    score = straight + (1.0 if same else 0.0)
                    if best is None or score > best[0]:
                        best = (score, j)
                if best is None:
                    return node
                j = best[1]
                used.add(j)
                through.add(node)
                rev = edges[j]["b"] == node
                if forward:
                    seq.append((j, rev))
                else:
                    seq.insert(0, (j, not rev))
                last_i = j
                node = edges[j]["a"] if rev else edges[j]["b"]
        nb = extend(edges[i0]["b"], i0, True)
        na = extend(edges[i0]["a"], i0, False)
        pts = []
        for j, rev in seq:
            p = list(reversed(edges[j]["pts"])) if rev else list(edges[j]["pts"])
            pts += p if not pts else p[1:]
        e_first = edges[seq[0][0]]
        e_last = edges[seq[-1][0]]
        main_a = e_first["main_b"] if seq[0][1] else e_first["main_a"]
        main_b = e_last["main_a"] if seq[-1][1] else e_last["main_b"]
        names = collections.Counter()
        hws = collections.Counter()
        for j, _ in seq:
            names[edges[j]["name"]] += plen(edges[j]["pts"])
            hws[edges[j]["hw"]] += plen(edges[j]["pts"])
        inner = []
        for k in range(len(seq) - 1):
            j, rev = seq[k]
            inner.append(edges[j]["a"] if rev else edges[j]["b"])
        name = names.most_common(1)[0][0]
        if len(set(base_name(n) for n in names)) == 1 and len(names) > 1:
            name = base_name(name)          # W + E Everett Ave in one street: "Everett Ave"
        streets.append({"name": name, "hw": hws.most_common(1)[0][0], "a": na, "b": nb,
                        "lanes": max(edges[j]["lanes"] for j, _ in seq), "width": max(edges[j]["width"] for j, _ in seq),
                        "pts": pts, "inner": inner, "main_a": main_a, "main_b": main_b,
                        "osm": sorted(set(edges[j]["osm"] for j, _ in seq))})
    return streets


def plan_joins(streets, npos, log):
    """a / b join specs and a commit order (each street after the streets it joins)."""
    passes = {}
    for i, s in enumerate(streets):
        for n in s["inner"]:
            passes[n] = i
    ends = collections.defaultdict(list)
    for i, s in enumerate(streets):
        ends[s["a"]].append(i)
        ends[s["b"]].append(i)
    deps = collections.defaultdict(set)
    for i, s in enumerate(streets):
        s["ja"] = None
        s["jb"] = None
        for end in ("a", "b"):
            n = s[end]
            if s["main_" + end]:
                continue
            if n in passes:
                s["j" + end] = passes[n]
            elif len(ends[n]) > 1:
                # Corner / Y where every street ends: join the highest-ranked other one.
                others = [j for j in ends[n] if j != i]
                s["j" + end] = ("end", others)
    # Resolve "ends here" joins: the first committed street keeps a free end, the rest join it.
    # Topological order by explicit pass-through joins first.
    order = []
    state = {}

    def visit(i, stack):
        if state.get(i) == 2:
            return
        if state.get(i) == 1:
            return       # cycle: resolved below (that join is dropped)
        state[i] = 1
        for end in ("a", "b"):
            j = streets[i]["j" + end]
            if isinstance(j, int):
                if state.get(j) == 1:
                    log.append("join cycle: %s %s end left free (on %s)" % (streets[i]["name"], end, streets[j]["name"]))
                    streets[i]["j" + end] = None
                    continue
                visit(j, stack)
        state[i] = 2
        order.append(i)
    for i in sorted(range(len(streets)), key=lambda i: (0 if streets[i]["main_a"] or streets[i]["main_b"] else 1, -len(streets[i]["inner"]))):
        visit(i, [])
    pos = {i: k for k, i in enumerate(order)}
    for i, s in enumerate(streets):
        for end in ("a", "b"):
            j = s["j" + end]
            if isinstance(j, tuple):
                cands = [k for k in j[1] if pos[k] < pos[i]]
                s["j" + end] = min(cands, key=lambda k: pos[k]) if cands else None
            elif isinstance(j, int) and pos[j] > pos[i]:
                log.append("order: %s joins later %s" % (s["name"], streets[j]["name"]))
                s["j" + end] = None
    return order


# =====================================================================================
# Buildings: houses on real lots, commercial boxes, civic sites
# =====================================================================================

# The town's kept lots from the old layout (ids are in players' saves: gaps,
# crystals, secrets, entered houses): kit, seed, enterable interior, the old
# lot's frontage and depth. Their houses and yards are built exactly as
# before (same seeds, same lot size); only where the lot stands is real.
SPECIAL = [
    ("b1", "ranch", 21, "garage", 18.2, 24.8), ("a2", "bungalow", 7, "doggy", 18.3, 24.8),
    ("c3", "ranch", 37, "window", 15.55, 24.8), ("d2", "farm", 43, "farm", 18.3, 24.8),
    ("b2", "cape", 23, "", 18.15, 24.8), ("c4", "bungalow", 39, "", 15.5, 24.8), ("b4", "ranch", 28, "", 18.15, 24.8),
    ("a4", "ranch", 14, "", 18.3, 24.8), ("d3", "ranch", 45, "", 18.3, 24.8),
    ("a1", "ranch", 3, "", 18.3, 24.8), ("a3", "farm", 11, "", 18.3, 24.8), ("b3", "bungalow", 25, "", 18.2, 24.8),
    ("c1", "bungalow", 31, "", 15.55, 24.8), ("c2", "cape", 34, "", 15.5, 24.8), ("d1", "cape", 41, "", 18.3, 24.8),
    ("d4", "bungalow", 47, "", 18.3, 24.8), ("e1", "ranch", 51, "", 17.2, 24.8), ("e2", "cape", 53, "", 17.2, 24.8),
    ("e3", "bungalow", 55, "", 19.15, 19.8), ("g1", "farm", 61, "", 20.8, 25.8), ("g2", "ranch", 63, "", 20.8, 25.8),
    ("g3", "bungalow", 65, "", 20.8, 25.8), ("g4", "ranch", 67, "", 20.95, 25.8), ("s1", "bungalow", 71, "", 12.6, 30.8),
    ("s2", "cape", 73, "", 12.6, 30.8), ("s3", "ranch", 77, "", 19.0, 14.8),
]
HOUSE_TAGS = {"house", "detached", "residential", "bungalow", "semidetached_house", "yes", "farm"}
SKIP_TAGS = {"garage", "garages", "shed", "carport", "roof", "hut", "greenhouse", "kiosk"}
OFFICE_LOT = (55.0, 13.5, 6.8, 4.8)      # sheriff office (office.gd LOT_X, -LOT_Z), half extents incl. porch, flag and car


class Corr:
    """Street corridors (centreline polylines + half width to the back of the sidewalk)."""

    def __init__(self, streets):
        self.segs = []
        for s in streets:
            hw, wk = s["hw_m"], s["walk_m"]
            for a, b in zip(s["pts"], s["pts"][1:]):
                self.segs.append((a, b, hw + wk, s))

    def dist(self, p, skip=None):
        best = (1e9, None, None)
        for a, b, e, s in self.segs:
            if skip is not None and s is skip:
                continue
            d, t, q = dist_seg(p, a, b)
            d -= e
            if d < best[0]:
                best = (d, s, (a, b))
        return best

    def poly_clear(self, poly, margin):
        """True if a convex polygon stays `margin` m outside every corridor."""
        for a, b, e, s in self.segs:
            for p in poly:
                if dist_seg(p, a, b)[0] < e + margin:
                    return False
            # segment through the polygon
            if seg_hits_poly(a, b, poly, e + margin):
                return False
        return True


def seg_hits_poly(a, b, poly, r):
    n = max(2, int(math.dist(a, b) / 2.0) + 1)
    cx = sum(p[0] for p in poly) / len(poly)
    cy = sum(p[1] for p in poly) / len(poly)
    rad = max(math.dist((cx, cy), p) for p in poly) + r
    if dist_seg((cx, cy), a, b)[0] > rad:
        return False
    for k in range(n + 1):
        q = (a[0] + (b[0] - a[0]) * k / n, a[1] + (b[1] - a[1]) * k / n)
        if point_in_poly(q, poly) or min(dist_seg(q, poly[i], poly[(i + 1) % len(poly)])[0] for i in range(len(poly))) < r:
            return True
    return False


def point_in_poly(p, poly):
    inside = False
    j = len(poly) - 1
    for i in range(len(poly)):
        if (poly[i][1] > p[1]) != (poly[j][1] > p[1]):
            x = poly[j][0] + (p[1] - poly[j][1]) * (poly[i][0] - poly[j][0]) / (poly[i][1] - poly[j][1])
            if p[0] < x:
                inside = not inside
        j = i
    return inside


def grow(poly, m):
    cx = sum(p[0] for p in poly) / len(poly)
    cy = sum(p[1] for p in poly) / len(poly)
    out = []
    for p in poly:
        dx, dy = p[0] - cx, p[1] - cy
        L = math.hypot(dx, dy) or 1.0
        out.append((p[0] + dx / L * m * 1.4142, p[1] + dy / L * m * 1.4142))
    return out


def frange(a, b, step):
    n = max(1, int(math.ceil((b - a) / step)))
    return [a + (b - a) * k / n for k in range(n + 1)]


def lot_xf(o, a):
    """Lot-local (u', v') -> town (u, v): rotate by a, then move to o."""
    c, s = math.cos(a), math.sin(a)
    return lambda u, v: (o[0] + u * c - v * s, o[1] + u * s + v * c)


def rect_l(L, u0, u1, v0, v1):
    return [L(u0, v0), L(u1, v0), L(u1, v1), L(u0, v1)]


def terrain_ok_poly(poly, water=None, slope=None):
    water = BUILD_WATER if water is None else water
    slope = BUILD_SLOPE if slope is None else slope
    cx = sum(p[0] for p in poly) / len(poly)
    cy = sum(p[1] for p in poly) / len(poly)
    for p in list(poly) + [(cx, cy)]:
        if not (WIN[0] <= p[0] <= WIN[1] and WIN[2] <= p[1] <= WIN[3]):
            return False
        if not usable(p[0], p[1], water, slope):
            return False
    return True


def in_ms_keep(poly):
    box = [(-MS_KEEP[0], -MS_KEEP[1]), (MS_KEEP[0], -MS_KEEP[1]), (MS_KEEP[0], MS_KEEP[1]), (-MS_KEEP[0], MS_KEEP[1])]
    o = OFFICE_LOT
    office = [(o[0] - o[2], o[1] - o[3]), (o[0] + o[2], o[1] - o[3]), (o[0] + o[2], o[1] + o[3] + 1.5), (o[0] - o[2], o[1] + o[3] + 1.5)]
    return rects_overlap(poly, box) or rects_overlap(poly, office)


class Space:
    """Occupied rectangles (buildings, yards) with a coarse spatial hash."""

    def __init__(self):
        self.items = []
        self.cells = collections.defaultdict(list)

    def _keys(self, poly):
        xs = [p[0] for p in poly]
        ys = [p[1] for p in poly]
        for i in range(int(math.floor(min(xs) / 20)), int(math.floor(max(xs) / 20)) + 1):
            for j in range(int(math.floor(min(ys) / 20)), int(math.floor(max(ys) / 20)) + 1):
                yield (i, j)

    def add(self, poly, tag):
        k = len(self.items)
        self.items.append((poly, tag))
        for key in self._keys(poly):
            self.cells[key].append(k)
        return k

    def hits(self, poly, ignore=()):
        seen = set()
        for key in self._keys(poly):
            for k in self.cells.get(key, []):
                if k in seen:
                    continue
                seen.add(k)
                p, tag = self.items[k]
                if tag in ignore or p is None:
                    continue
                if rects_overlap(poly, p):
                    yield k, tag

    def remove(self, k):
        self.items[k] = (None, self.items[k][1])


def classify(b, area, ext):
    t = b["b"]
    if t in SKIP_TAGS:
        return "skip"
    named = b["name"] or b["amenity"] or b["shop"]
    if t in HOUSE_TAGS and not named and 42.0 <= area <= 330.0 and max(ext) <= 26.0:
        return "house"
    if area < 42.0:
        return "skip"
    return "box"


def house_kit(area, w, d, seed):
    r = (seed * 7919 % 1000) / 1000.0
    if area < 95.0:
        return "bungalow"
    if area < 145.0:
        return "farm" if (r < 0.35 and w <= 12.0) else "cape"
    return "ranch"


KIT_W = {"ranch": (9.0, 17.0), "farm": (8.0, 11.5), "bungalow": (7.0, 10.0), "cape": (8.0, 12.0)}
KIT_D = {"ranch": (7.6, 11.5), "farm": (7.5, 10.5), "bungalow": (8.5, 13.0), "cape": (7.5, 10.0)}


CLASS_RANK = {"primary": 0, "secondary": 1, "tertiary": 2, "residential": 3, "unclassified": 4, "living_street": 5}


def nearest_street(c, corr, tie=3.0):
    """(distance beyond the corridor, street, segment, closest point) of the
    street a building at c fronts: the nearest one, or a higher-class street
    no more than `tie` m further (a corner lot faces the bigger street)."""
    best = {}
    for a, b, e, s in corr.segs:
        d, t, q = dist_seg(c, a, b)
        d -= e
        k = id(s)
        if k not in best or d < best[k][0]:
            best[k] = (d, s, (a, b), q)
    if not best:
        return None
    ds = sorted(best.values(), key=lambda x: x[0])
    pick = ds[0]
    for o in ds[1:]:
        if o[0] - ds[0][0] > tie:
            break
        if CLASS_RANK.get(o[1]["hw"], 9) < CLASS_RANK.get(pick[1]["hw"], 9):
            pick = o
    return pick


def facing_from(c, ang, e0, e1, corr):
    """Front direction and the house's w / d. The footprint keeps its real
    (OSM) orientation: the front is the side of its oriented rectangle whose
    normal points most toward the street it fronts (the door goes there)."""
    r = nearest_street(c, corr)
    if r is None:
        return None
    d, s, seg, q = r
    nx, ny = c[0] - q[0], c[1] - q[1]
    L = math.hypot(nx, ny) or 1.0
    to_street = (-nx / L, -ny / L)
    axes = [(math.cos(ang), math.sin(ang), e1, e0), (-math.sin(ang), math.cos(ang), e0, e1)]
    best = None
    for ax, ay, w, dd in axes:
        for sg in (1.0, -1.0):
            dot = (ax * sg) * to_street[0] + (ay * sg) * to_street[1]
            if best is None or dot > best[0]:
                best = (dot, (ax * sg, ay * sg), w, dd)
    cosang, f, w, dd = best
    edge = s["hw_m"] + s["walk_m"]
    # Distance from the centre to the front line measured along f (the lot
    # frame turns with the house, not with the street).
    along = d / max(cosang, 0.6)
    return f, w, dd, s, along + edge


def _cluster(vals, tol=0.6):
    out = []
    for v in sorted(vals):
        if out and v - out[-1][-1] < tol:
            out[-1].append(v)
        else:
            out.append([v])
    return [sum(g) / len(g) for g in out]


def rect_parts(poly, max_parts=4):
    """A footprint (house axes: x along the front, b back from it) as
    rectangles [x0, x1, b0, b1]: the largest first (the house body), then the
    wings (L, T and U shaped houses). Cells between the polygon's distinct
    coordinates are kept if their centre is inside."""
    xs = _cluster([p[0] for p in poly])
    bs = _cluster([p[1] for p in poly])
    nx, nb = len(xs) - 1, len(bs) - 1
    if nx < 1 or nb < 1:
        return []
    inside = [[point_in_poly(((xs[i] + xs[i + 1]) * 0.5, (bs[j] + bs[j + 1]) * 0.5), poly) for j in range(nb)] for i in range(nx)]
    used = [[False] * nb for _ in range(nx)]
    out = []
    for k in range(max_parts):
        best = None
        for i0 in range(nx):
            for j0 in range(nb):
                for i1 in range(i0, nx):
                    if not inside[i1][j0] or used[i1][j0]:
                        break
                    for j1 in range(j0, nb):
                        if not all(inside[i][j1] and not used[i][j1] for i in range(i0, i1 + 1)):
                            break
                        A = (xs[i1 + 1] - xs[i0]) * (bs[j1 + 1] - bs[j0])
                        if best is None or A > best[0]:
                            best = (A, i0, i1, j0, j1)
        if best is None:
            break
        A, i0, i1, j0, j1 = best
        r = [xs[i0], xs[i1 + 1], bs[j0], bs[j1 + 1]]
        if k > 0 and (A < 8.0 or min(r[1] - r[0], r[3] - r[2]) < 2.4):
            break
        out.append(r)
        for i in range(i0, i1 + 1):
            for j in range(j0, j1 + 1):
                used[i][j] = True
    return out


def plan_buildings(local, alpha, streets, log):
    corr = Corr(streets)
    cand = []
    for b in local["buildings"]:
        pts = [to_town(p, alpha) for p in b["pts"]]
        cu = sum(p[0] for p in pts) / len(pts)
        cv = sum(p[1] for p in pts) / len(pts)
        if not (WIN[0] - 20 < cu < WIN[1] + 20 and WIN[2] - 20 < cv < WIN[3] + 20):
            continue
        if len(pts) > 3 and math.dist(pts[0], pts[-1]) < 0.01:
            pts = pts[:-1]
        area = poly_area(pts)
        ou, ov, ang, e0, e1 = obb(pts)
        kind = classify(b, area, (e0, e1))
        if kind == "skip":
            continue
        poly = rect_corners(ou, ov, ang, e0 * 0.5, e1 * 0.5)
        if not terrain_ok_poly(poly):
            continue
        if in_ms_keep(poly):
            continue
        cand.append({"osm": b["osm"], "kind": kind, "c": (ou, ov), "ang": ang, "e0": e0, "e1": e1, "area": area, "poly": poly,
                     "pts": simplify(pts + [pts[0]], 0.3)[:-1], "shop": b["shop"], "bname": b["name"],
                     "name": b["name"] or b["shop"] or "", "amenity": b["amenity"], "tag": b["b"], "levels": b["levels"]})
    log.append("buildings in the window on usable ground: %d (%d houses, %d boxes)" % (
        len(cand), sum(1 for c in cand if c["kind"] == "house"), sum(1 for c in cand if c["kind"] == "box")))
    return cand, corr


def civic_sites(cand, corr, streets, log):
    """Civic compounds (school + gym + playground, church, ballpark, fire station):
    OSM's are outside the window the game terrain can take, so each goes where
    it displaces the fewest real buildings, fronting a street, near the spot
    the old town had it relative to Main Street."""
    # Compound pieces in the compound frame (front toward the street = -v'; origin on the lot front line).
    specs = {
        "school": {"pieces": {"school": (0.0, 9.0, 19.6, 6.5), "gym": (9.0, 34.0, 11.7, 15.2), "playground": (-12.5, 34.5, 6.0, 12.0)},
                   "box": (-21.0, 22.0, 0.0, 51.0), "near": (290.0, 245.0)},
        "church": {"pieces": {"church": (0.0, 17.0, 5.8, 13.0)}, "box": (-8.0, 8.0, 0.0, 32.0), "near": (-1034.0, 42.0)},
        "fire": {"pieces": {"fire": (0.0, 7.0, 6.6, 5.6)}, "box": (-8.0, 8.0, 0.0, 14.0), "near": (-12.0, -180.0)},
        "park": {"pieces": {"home": (0.0, 10.0, 0.0, 0.0)}, "box": (-31.0, 31.0, 0.0, 57.0), "near": (294.0, -59.0)},
    }
    # "near": the real OSM spot (town frame): Central Park, East Sutherlin Primary School (its
    # grounds reach the window's north edge), the place of worship on W Central Ave, Sutherlin
    # Fire Department. The dist weight pulls each compound onto it.
    out = {}
    taken = []
    for name in ["park", "school", "church", "fire"]:
        sp = specs[name]
        best = None
        for s in streets:
            if s["hw"] == "primary" or "Central" in s["name"]:
                continue
            rs = resample(s["pts"], 4.0)
            for i in range(2, len(rs) - 2):
                p = rs[i]
                tdir = (rs[i + 1][0] - rs[i - 1][0], rs[i + 1][1] - rs[i - 1][1])
                L = math.hypot(*tdir) or 1.0
                tdir = (tdir[0] / L, tdir[1] / L)
                for side in (1.0, -1.0):
                    f = (tdir[1] * side, -tdir[0] * side)          # front direction (toward the street)
                    o = (p[0] - f[0] * (s["hw_m"] + s["walk_m"] + 1.0), p[1] - f[1] * (s["hw_m"] + s["walk_m"] + 1.0))
                    a = math.atan2(f[0], -f[1])
                    Lx = lot_xf(o, a)
                    bx = sp["box"]
                    poly = rect_l(Lx, bx[0], bx[1], bx[2], bx[3])
                    if not terrain_ok_poly(poly, BUILD_WATER, BUILD_SLOPE) or in_ms_keep(poly):
                        continue
                    samples = [Lx(uu, vv) for uu in frange(bx[0], bx[1], 6.0) for vv in frange(bx[2], bx[3], 6.0)]
                    if not all(usable(q[0], q[1], BUILD_WATER, 0.16) for q in samples):
                        continue
                    smax = max(gsample("slope", *world(q[0], q[1])) for q in samples)
                    if not corr.poly_clear(rect_l(Lx, bx[0], bx[1], bx[2] + 0.6, bx[3]), 0.0):
                        continue
                    if any(rects_overlap(poly, t) for t in taken):
                        continue
                    lost = sum(c["area"] for c in cand if rects_overlap(poly, c["poly"]))
                    score = lost + 2.0 * math.dist(o, sp["near"]) + 1500.0 * smax
                    if best is None or score < best[0]:
                        best = (score, o, a, poly, lost)
        if best is None:
            log.append("civic %s: no site" % name)
            continue
        _, o, a, poly, lost = best
        taken.append(poly)
        Lx = lot_xf(o, a)
        pieces = {}
        for k, (pu, pv, hu, hv) in sp["pieces"].items():
            c = Lx(pu, pv)
            pieces[k] = {"u": round(c[0], 2), "v": round(c[1], 2), "a": round(a, 4)}
        out[name] = {"o": (round(o[0], 2), round(o[1], 2)), "a": round(a, 4), "pieces": pieces, "poly": poly}
        log.append("civic %s at (%.0f, %.0f) a %.0f deg, displaces %.0f m2 of real buildings" % (name, o[0], o[1], math.degrees(a), lost))
    return out


REASONS = collections.Counter()
ESSENTIAL = 9     # the first SPECIAL entries keep the old lot (enterable houses, gap and crystal toys)


def storefronts(boxes, corr, local, alpha, log):
    """Shops and offices: their real outline (OSM polygon), the side that
    fronts the street, and the storefronts along it. A building with several
    businesses (OSM shop / amenity / office points inside it or just outside
    its walls, plus its own name) gets one storefront per business, in the
    order they stand along the street; long unnamed blocks are split into a
    few units too (a strip of separate shops, not one big box)."""
    pois = []
    for p in local["points"]:
        k = p["kind"]
        if not p["name"] or not (k.startswith("shop=") or k.startswith("office=") or k in (
                "restaurant", "fast_food", "cafe", "bank", "pharmacy", "bar", "pub", "fuel", "veterinary", "dentist",
                "doctors", "clinic", "storage_rental", "pet_grooming", "post_office", "library", "ice_cream")):
            continue
        pois.append((to_town(p["p"], alpha), p["name"]))
    owner = {}
    for i, (q, nm) in enumerate(pois):
        best = None
        for bi, b in enumerate(boxes):
            pts = b["pts"]
            if point_in_poly(q, pts):
                d = 0.0
            else:
                d = min(dist_seg(q, pts[k], pts[(k + 1) % len(pts)])[0] for k in range(len(pts)))
            if d <= 10.0 and (best is None or d < best[0]):
                best = (d, bi)
        if best is not None:
            owner.setdefault(best[1], []).append(i)
    nsplit = 0
    for bi, b in enumerate(boxes):
        pts = list(b["pts"])
        if sum(a[0] * c2[1] - c2[0] * a[1] for a, c2 in zip(pts, pts[1:] + pts[:1])) < 0:
            pts.reverse()                                   # counter-clockwise (u east, v north)
        b["pts"] = pts
        cands = []
        for k in range(len(pts)):
            a, c2 = pts[k], pts[(k + 1) % len(pts)]
            L = math.dist(a, c2)
            if L < 3.0:
                continue
            n = ((c2[1] - a[1]) / L, -(c2[0] - a[0]) / L)   # outward normal (CCW)
            m = ((a[0] + c2[0]) * 0.5, (a[1] + c2[1]) * 0.5)
            r = nearest_street(m, corr, 6.0)
            if r is None:
                continue
            d, st, seg, q = r
            tl = math.dist(q, m) or 1.0
            dot = n[0] * (q[0] - m[0]) / tl + n[1] * (q[1] - m[1]) / tl
            if dot < 0.6:
                continue
            cands.append((d - 6.0 * dot - 0.15 * L, k, L, d, id(st)))
        if not cands:
            k = max(range(len(pts)), key=lambda k: math.dist(pts[k], pts[(k + 1) % len(pts)]))
            cands = [(0.0, k, math.dist(pts[k], pts[(k + 1) % len(pts)]), 0.0, 0)]
        cands.sort()
        main = cands[0]
        b["front"] = main[1]
        # Every wall that faces the same street within a shop's depth is a
        # front too (stepped fronts, a strip set back in the middle).
        fronts = [c for c in cands if c[4] == main[4] and c[3] <= main[3] + 12.0 and c[2] >= 4.0] or [main]
        fronts.sort(key=lambda c: c[1])
        own = b.get("bname") or ""
        named = {c[1]: [] for c in fronts}
        if own:
            named[main[1]].append((0.5, own))
        for i in owner.get(bi, []):
            q, nm = pois[i]
            if nm == own or any(nm == x[1] for v in named.values() for x in v):
                continue
            bestf = None
            for c in fronts:
                a, c2 = pts[c[1]], pts[(c[1] + 1) % len(pts)]
                dd, t, _ = dist_seg(q, a, c2)
                if bestf is None or dd < bestf[0]:
                    bestf = (dd, c[1], t)
            named[bestf[1]].append((bestf[2], nm))
        nnamed = sum(len(v) for v in named.values())
        total = sum(c[2] for c in fronts)
        units = []
        for c in fronts:
            k, L = c[1], c[2]
            nm = sorted(named[k])
            if nnamed == 1 and own and len(owner.get(bi, [])) == 0:
                n = 1 if k == main[1] else 0          # one business: one storefront
            elif nm:
                n = max(len(nm), min(5, int(round(L / 12.0))))
            elif nnamed == 0 and total < 18.0:
                n = 1 if k == main[1] else 0
            else:
                n = max(1, min(5, int(round(L / 10.0)))) if L >= 6.0 else 0
            us = [[k, round(j / n, 4), round((j + 1) / n, 4), ""] for j in range(n)]
            free = list(range(n))
            for t, name in nm:
                j = min(free, key=lambda j: abs((j + 0.5) / n - t))
                us[j][3] = name
                free.remove(j)
            units += us
        if len(units) > 1:
            nsplit += 1
        b["units"] = units
    log.append("storefronts: %d buildings split into several shops; %d named businesses placed" % (
        nsplit, sum(1 for b in boxes for u in b["units"] if u[3])))


def plan_houses(cand, corr, civic, streets, log):
    space = Space()
    for name, cv in civic.items():
        space.add(cv["poly"], "civic")
    houses = []
    boxes = []
    for c in cand:
        if any(rects_overlap(c["poly"], cv["poly"]) for cv in civic.values()):
            continue
        if c["kind"] == "box":
            if corr.dist(c["c"])[0] > 45.0:
                continue
            if not corr.poly_clear(c["poly"], 0.4):
                ok = False
                for k in range(1, 8):
                    sh = 0.4 * k
                    poly = rect_corners(c["c"][0], c["c"][1], c["ang"], max(2.0, c["e0"] * 0.5 - sh), max(2.0, c["e1"] * 0.5 - sh))
                    if corr.poly_clear(poly, 0.4):
                        c["poly"] = poly
                        # The real outline shrinks with it (in the rectangle's axes).
                        fx = max(2.0, c["e0"] * 0.5 - sh) / (c["e0"] * 0.5)
                        fy = max(2.0, c["e1"] * 0.5 - sh) / (c["e1"] * 0.5)
                        ca, sa = math.cos(c["ang"]), math.sin(c["ang"])
                        sp = []
                        for q in c["pts"]:
                            dx, dy = q[0] - c["c"][0], q[1] - c["c"][1]
                            lx, ly = (dx * ca + dy * sa) * fx, (-dx * sa + dy * ca) * fy
                            sp.append((c["c"][0] + lx * ca - ly * sa, c["c"][1] + lx * sa + ly * ca))
                        c["pts"] = sp
                        c["e0"] = max(4.0, c["e0"] - 2 * sh)
                        c["e1"] = max(4.0, c["e1"] - 2 * sh)
                        ok = True
                        break
                if not ok:
                    continue
            if list(space.hits(c["poly"])):
                continue
            space.add(c["poly"], "box")
            boxes.append(c)
        else:
            houses.append(c)
    plans = []
    for c in houses:
        r = facing_from(c["c"], c["ang"], c["e0"], c["e1"], corr)
        if r is None:
            continue
        f, w, d, st, dist_centre = r
        seed = c["osm"] % 100000
        # The real footprint as a body (its largest rectangle) and wings, in
        # the house's axes (x along the front, b back from it).
        uax = (-f[1], f[0])
        loc = [((p[0] - c["c"][0]) * uax[0] + (p[1] - c["c"][1]) * uax[1], -((p[0] - c["c"][0]) * f[0] + (p[1] - c["c"][1]) * f[1])) for p in c["pts"]]
        parts = rect_parts(loc) if len(loc) >= 4 else []
        wings = []
        if parts:
            m = parts[0]
            ma = (m[1] - m[0]) * (m[3] - m[2])
            if ma >= 35.0 and ma >= 0.45 * c["area"]:
                mx, mb = (m[0] + m[1]) * 0.5, (m[2] + m[3]) * 0.5
                c["c"] = (c["c"][0] + uax[0] * mx - f[0] * mb, c["c"][1] + uax[1] * mx - f[1] * mb)
                w, d = m[1] - m[0], m[3] - m[2]
                dist_centre += mb
                wings = [[q[0] - mx, q[1] - mx, q[2] - mb, q[3] - mb] for q in parts[1:]]
        c.update({"f": f, "a": math.atan2(f[0], -f[1]), "w": w, "d": d, "street": st, "dist": dist_centre,
                  "kit": house_kit(w * d, w, d, seed), "seed": seed, "wings": wings})
        c["fpk"] = space.add(c["poly"], "fp")
        plans.append(c)
    # 1. The old town's essential lots (enterable houses, gap / crystal toys), their
    #    old lot size, on real house lots near Main Street.
    plans.sort(key=lambda c: math.hypot(c["c"][0], c["c"][1] * 1.2))
    used = set()
    specials = []
    for sid, kit, seed, enter, fw, depth in SPECIAL[:ESSENTIAL]:
        placed = None
        for c in plans:
            if c["osm"] in used or "Central" in c["street"]["name"]:
                continue
            edge = c["street"]["hw_m"] + c["street"]["walk_m"]
            o = (c["c"][0] + c["f"][0] * (c["dist"] - edge), c["c"][1] + c["f"][1] * (c["dist"] - edge))
            Lx = lot_xf(o, c["a"])
            lot = rect_l(Lx, -fw * 0.5, fw * 0.5, 0.15, depth)
            if not terrain_ok_poly(lot) or in_ms_keep(lot):
                continue
            if not corr.poly_clear(rect_l(Lx, -fw * 0.5, fw * 0.5, 0.4, depth), 0.0):
                continue
            hit = [(k, tag) for k, tag in space.hits(lot) if k != c["fpk"]]
            if any(tag != "fp" for k, tag in hit) or len(hit) > 1:
                continue
            under = [p for p in plans if any(k == p["fpk"] for k, _ in hit)]
            if any(p["area"] > 140 or p["osm"] in used for p in under):
                continue
            placed = (c, o, lot, under)
            break
        if placed is None:
            log.append("special lot %s: no place" % sid)
            continue
        c, o, lot, under = placed
        for p in [c] + under:
            used.add(p["osm"])
            space.remove(p["fpk"])
        space.add(lot, "special")
        specials.append({"id": sid, "kit": kit, "seed": seed, "enter": enter, "o": o, "a": c["a"], "u0": -fw * 0.5, "u1": fw * 0.5,
                         "v0": 0.0, "v1": depth, "street": c["street"]["name"], "osm": c["osm"], "walk": c["street"]["walk_m"]})
    log.append("essential lots placed: %d / %d" % (len(specials), ESSENTIAL))
    # 2. Every other real house: a house from its own footprint, facing its street.
    plain = []
    for c in plans:
        if c["osm"] in used:
            continue
        h = fit_house(c, corr, space)
        if h is not None:
            plain.append(h)
    nreal = len(plain)
    log.append("real houses rejected: %s" % dict(REASONS))
    # 3. Fill the empty frontage along the streets with lots (OSM has no house there).
    nfill = 0
    # Central Ave first: a corner lot on it faces Central (as its address does),
    # not the side street.
    for s in sorted(streets, key=lambda s: (0 if "Central" in s["name"] else 1, CLASS_RANK.get(s["hw"], 9))):
        edge = s["hw_m"] + s["walk_m"]
        rs = resample(s["pts"], 3.0)
        for side in (1.0, -1.0):
            i = 3
            while i < len(rs) - 3:
                p = rs[i]
                if "Central" in s["name"] and p[0] > -150.0:
                    i += 1              # E Central / downtown: shops, the school district, the stores (OSM)
                    continue
                t = (rs[i + 1][0] - rs[i - 1][0], rs[i + 1][1] - rs[i - 1][1])
                L = math.hypot(*t) or 1.0
                f = (t[1] / L * side, -t[0] / L * side)
                seed = int(abs(p[0] * 73.0 + p[1] * 191.0 + side * 7.0)) % 100000
                kit = ["ranch", "bungalow", "cape", "ranch", "farm", "bungalow"][seed % 6]
                w = {"ranch": 13.0 + (seed % 5) * 0.5, "bungalow": 8.6, "cape": 10.0, "farm": 9.8}[kit]
                d = {"ranch": 9.0, "bungalow": 10.8, "cape": 8.4, "farm": 8.6}[kit]
                setback = 6.5 + (seed % 7) * 0.3
                dist = edge + setback + d * 0.5
                cc = (p[0] - f[0] * dist, p[1] - f[1] * dist)
                c = {"osm": 900000 + seed, "c": cc, "f": f, "a": math.atan2(f[0], -f[1]), "w": w + (6.6 if kit == "ranch" and seed % 3 == 0 else 0.0),
                     "d": d, "street": s, "dist": dist, "kit": kit, "seed": seed, "poly": None, "fill": True}
                h = fit_house(c, corr, space)
                if h is not None:
                    plain.append(h)
                    nfill += 1
                    i += 6
                else:
                    i += 1
    log.append("houses: %d from OSM footprints, %d filled along the streets" % (nreal, nfill))
    for h in plain:
        if h["v1"] > 40 or h["u1"] - h["u0"] > 36:
            log.append("odd lot %s %s o %s v1 %.1f u %.1f..%.1f" % (h["osm"], h["street"], h["o"], h["v1"], h["u0"], h["u1"]))
    # 4. The rest of the old ids (yard toys, porch people) go to houses with a backyard.
    rest = [sp for sp in SPECIAL[ESSENTIAL:]]
    pool = sorted([h for h in plain if h["v1"] - (h["bv"] + h["d"] * 0.5) >= 7.0 and h["u1"] - h["u0"] >= 13.0 and h["garage"]["kind"] != "none"],
                  key=lambda h: math.hypot(*h["o"]))
    for sp, h in zip(rest, pool):
        h["id"] = sp[0]
    log.append("old lot ids on footprint houses: %d / %d" % (min(len(rest), len(pool)), len(rest)))
    return specials, plain, boxes


def fit_house(c, corr, space):
    kit = c["kit"]
    if c.get("fill"):
        w = min(max(c["w"], KIT_W[kit][0]), KIT_W[kit][1])
        d = min(max(c["d"], KIT_D[kit][0]), KIT_D[kit][1])
    else:
        # A real footprint keeps its size (within what the kits can build).
        w = min(max(c["w"], 6.5), 22.0)
        d = min(max(c["d"], 6.5), 15.0)
    edge = c["street"]["hw_m"] + c["street"]["walk_m"]
    f = c["f"]
    a = c["a"]
    # Lot frame origin: on the lot's front line (back of the sidewalk) in front of the footprint.
    o = (c["c"][0] + f[0] * (c["dist"] - edge), c["c"][1] + f[1] * (c["dist"] - edge))
    Lx = lot_xf(o, a)
    bv = c["dist"] - edge                      # body centre, metres back from the front line
    rng = (c["seed"] * 2654435761) % 4294967296
    gside = -1.0 if (rng >> 7) % 2 == 0 else 1.0
    # Garage: ranches with a long footprint keep it inside the footprint.
    body_u = 0.0
    if kit == "ranch" and c["w"] >= 15.5:
        gw, gkind = 6.6, "garage2"
        bw = min(max(c["w"] - gw, 9.0), 13.0)
        body_u = -gside * gw * 0.5
        w = bw
    elif kit == "ranch":
        gw, gkind = 6.6, "garage1"
    elif kit == "farm":
        gw, gkind = 3.6, "garage1" if (rng >> 9) % 2 == 0 else "carport"
    elif kit == "bungalow":
        gw, gkind = 3.4, "carport"
    else:
        gw, gkind = 3.8, "garage1"
    gd = 6.8 if gkind != "carport" else 6.0
    # Setback: the porch and stoop (1.8 m) stay off the sidewalk.
    min_bv = d * 0.5 + 2.6
    if bv < min_bv:
        if min_bv - bv > 3.5:
            REASONS["too close to street"] += 1
            return None
        bv = min_bv
    setback = bv - d * 0.5
    if setback > (18.0 if c.get("fill") else 40.0):
        REASONS["far from its street"] += 1
        return None

    def garage_at(side, gw_, gd_, kind):
        gu = body_u + side * (w * 0.5 + gw_ * 0.5)
        if kind in ("garage1", "garage2") and kit == "ranch":
            gv = setback + 0.6 + gd_ * 0.5
        elif kit in ("farm", "bungalow"):
            gv = setback + d - gd_ * 0.5 + 1.0
        else:
            gv = setback + 0.6 + gd_ * 0.5
        return gu, gv

    # Same box town_layout reports as the house's footprint (porch margin all round).
    body = rect_l(Lx, body_u - w * 0.5 - 0.6, body_u + w * 0.5 + 0.6, setback - 1.8, setback + d + 0.6)
    if not corr.poly_clear(body, 0.3):
        REASONS["body on a street"] += 1
        return None
    if not terrain_ok_poly(body) or in_ms_keep(body):
        REASONS["terrain / main street"] += 1
        return None
    own = c.get("fpk", -1)
    hh = [tg for k, tg in space.hits(body, ("lot",)) if k != own]
    if hh:
        REASONS["body hits " + ",".join(sorted(set(hh)))] += 1
        return None
    # Wings of the real footprint (lot frame): kept where they are clear.
    wings = []
    for q in c.get("wings", []):
        wr = [q[0], q[1], bv + q[2], bv + q[3]]
        wp = rect_l(Lx, wr[0] - 0.1, wr[1] + 0.1, wr[2] - 0.1, wr[3] + 0.1)
        if wr[2] < 0.6 or not corr.poly_clear(wp, 0.2) or not terrain_ok_poly(wp) or in_ms_keep(wp):
            continue
        if [k for k, tg in space.hits(wp, ("lot",)) if k != own]:
            continue
        wings.append([round(v, 2) for v in wr])
    wing_polys = [rect_l(Lx, q[0], q[1], q[2], q[3]) for q in wings]
    tries = [(gside, gw, gd, gkind), (-gside, gw, gd, gkind), (gside, 3.0, 6.0, "carport"), (-gside, 3.0, 6.0, "carport")]
    garage = None
    for side, gw_, gd_, kind in tries:
        gu, gv = garage_at(side, gw_, gd_, kind)
        gpoly = rect_l(Lx, gu - gw_ * 0.5 - 0.3, gu + gw_ * 0.5 + 0.3, gv - gd_ * 0.5 - 0.3, gv + gd_ * 0.5 + 0.3)
        # the driveway too (front line -> garage), it must not cross another building
        dpoly = rect_l(Lx, gu - gw_ * 0.5, gu + gw_ * 0.5, 0.0, gv - gd_ * 0.5)
        if not corr.poly_clear(gpoly, 0.3) or not terrain_ok_poly(gpoly):
            continue
        if [k for k, tg in space.hits(gpoly, ("lot",)) if k != own] or [k for k, tg in space.hits(dpoly, ("lot",)) if k != own] or (rects_overlap(gpoly, body) and kind != "garage2") or in_ms_keep(gpoly):
            continue
        if any(rects_overlap(gpoly, wp) or rects_overlap(dpoly, wp) for wp in wing_polys):
            continue
        garage = (side, gw_, gd_, kind, gu, gv, gpoly)
        break
    if garage is None:
        garage = (gside, 0.0, 0.0, "none", body_u, setback, None)
    side, gw_, gd_, kind, gu, gv, gpoly = garage
    # Lot: grow sideways and back while it hits no other building or street.
    lo = min([body_u - w * 0.5, gu - gw_ * 0.5] + [q[0] for q in wings]) - 1.0
    hi = max([body_u + w * 0.5, gu + gw_ * 0.5] + [q[1] for q in wings]) + 1.0
    back = max([setback + d + 1.5] + [q[3] + 1.0 for q in wings])
    if own >= 0:
        space.remove(own)
    space_k = space.add(body, "house")
    wks = [space.add(wp, "house") for wp in wing_polys]
    gk = space.add(gpoly, "garage") if gpoly is not None else -1

    def free(u0, u1, v0, v1):
        p = rect_l(Lx, u0, u1, v0, v1)
        return corr.poly_clear(rect_l(Lx, u0, u1, max(v0, 0.5), v1), 0.0) and terrain_ok_poly(p) and not [k for k, tg in space.hits(p, ("lot",)) if k != space_k and k != gk and k not in wks]
    for _ in range(12):
        if free(lo - 1.0, hi, setback + d + 0.8, back):
            lo -= 1.0
        if free(lo, hi + 1.0, setback + d + 0.8, back):
            hi += 1.0
    while back < setback + d + 22.0 and free(lo, hi, setback + d + 0.8, back + 1.0):
        back += 1.0
    lo = max(lo, min([body_u - w * 0.5 - 9.0] + [q[0] - 1.0 for q in wings]))
    hi = min(hi, max([body_u + w * 0.5 + 9.0] + [q[1] + 1.0 for q in wings]))
    space.add(rect_l(Lx, lo, hi, 0.0, back), "lot")
    return {"osm": c["osm"], "kit": kit, "seed": c["seed"], "o": o, "a": a, "w": round(w, 2), "d": round(d, 2), "bu": round(body_u, 2),
            "bv": round(setback + d * 0.5, 2), "setback": round(setback, 2), "u0": round(lo, 2), "u1": round(hi, 2), "v0": 0.0,
            "v1": round(back, 2), "garage": {"side": side, "w": gw_, "d": gd_, "kind": kind, "u": round(gu, 2), "v": round(gv, 2)},
            "street": c["street"]["name"], "fp": c["poly"], "fill": c.get("fill", False), "id": "", "walk": c["street"]["walk_m"],
            "wings": wings}


# =====================================================================================
# Main
# =====================================================================================

def main():
    global GRID
    grids = sys.argv[1]
    GRID = load_grids(grids)
    nodes, ntags, ways = parse(RAW)
    local = to_local(nodes, ntags, ways)
    json.dump(local, open(os.path.join(HERE, "sutherlin_osm.json"), "w"), separators=(",", ":"))
    alpha = central_alpha(local)
    log = ["Central Ave bearing %.2f deg north of east" % math.degrees(alpha)]
    edges, npos = build_streets(local, alpha, log)
    streets = chain_streets(edges, log)
    order = plan_joins(streets, npos, log)
    for s in streets:
        hw, wk = HW_OF.get(s["hw"], HW_DEFAULT)
        lanes = int(s.get("lanes") or 0)
        if s.get("width"):
            hw = s["width"] * 0.5           # OSM width= (carriageway, metres)
        if "Central" in s["name"]:
            # Central Ave (OR 138 / OR 99, primary + secondary): OSM gives two
            # travel lanes and a centre turn lane (lanes=3, turn:lanes:both_ways=left);
            # 3.3 m lanes plus a parking lane each side, a wide sidewalk. Main
            # Street (the POI) keeps its own 10 m asphalt; the planner tapers
            # into it (road_planner _commit_town).
            lanes = max(lanes, 3)
            hw, wk = lanes * 3.3 * 0.5 + 2.2, 2.5
        s["hw_m"], s["walk_m"] = round(hw, 2), wk
        s["lanes"] = lanes or 2
        s["centre"] = 1 if (s["hw"] in ("primary", "secondary") or "Central" in s["name"]) else 0
    cand, corr = plan_buildings(local, alpha, streets, log)
    civic = civic_sites(cand, corr, streets, log)
    specials, plain, boxes = plan_houses(cand, corr, civic, streets, log)
    storefronts(boxes, corr, local, alpha, log)
    for l in log:
        print("LOG", l)
    for k, i in enumerate(order):
        s = streets[i]
        print("%2d %-24s %-11s len %5.0f  a %s b %s main %s/%s" % (k, s["name"], s["hw"], plen(s["pts"]),
              s["ja"] if s["ja"] is None else streets[s["ja"]]["name"], s["jb"] if s["jb"] is None else streets[s["jb"]]["name"],
              s["main_a"], s["main_b"]))
    town = {"streets": streets, "order": order, "civic": civic, "specials": specials, "plain": plain, "boxes": boxes}
    if len(sys.argv) > 2:
        preview(sys.argv[2], local, alpha, town)
    return town, local, alpha


def preview(path, local, alpha, town):
    streets = town["streets"]
    from PIL import Image, ImageDraw
    S = 1.6
    W = int((WIN[1] - WIN[0] + 80) * S)
    Hh = int((WIN[3] - WIN[2] + 80) * S)
    im = Image.new("RGB", (W, Hh), (235, 235, 225))
    d = ImageDraw.Draw(im)

    def P(p):
        return ((p[0] - WIN[0] + 40) * S, (WIN[3] + 40 - p[1]) * S)
    # terrain tint
    for gu in range(int(WIN[0]) - 40, int(WIN[1]) + 40, 4):
        for gv in range(int(WIN[2]) - 40, int(WIN[3]) + 40, 4):
            x, z = world(gu, gv)
            wdv = gsample("wd", x, z)
            col = None
            if wdv <= 0:
                col = (90, 130, 220)
            elif wdv < 13:
                col = (215, 170, 170)
            elif gsample("slope", x, z) > STREET_SLOPE:
                col = (200, 185, 160)
            if col:
                a = P((gu, gv))
                d.rectangle([a[0], a[1], a[0] + 4 * S, a[1] + 4 * S], fill=col)
    for b in local["buildings"]:
        pts = [to_town(p, alpha) for p in b["pts"]]
        d.polygon([P(p) for p in pts], outline=(150, 120, 100))
    for s in streets:
        d.line([P(p) for p in s["pts"]], fill=(40, 40, 40), width=3)
        m = s["pts"][len(s["pts"]) // 2]
        d.text(P(m), short_name(s["name"]), fill=(0, 0, 160))
    for h in town["plain"] + town["specials"]:
        Lx = lot_xf(h["o"], h["a"])
        d.polygon([P(p) for p in rect_l(Lx, h["u0"], h["u1"], h["v0"], h["v1"])], outline=(120, 170, 120))
        if "w" in h:
            d.polygon([P(p) for p in rect_l(Lx, h["bu"] - h["w"] * 0.5, h["bu"] + h["w"] * 0.5, h["bv"] - h["d"] * 0.5, h["bv"] + h["d"] * 0.5)], fill=(230, 200, 120))
            g = h["garage"]
            if g["kind"] != "none":
                d.polygon([P(p) for p in rect_l(Lx, g["u"] - g["w"] * 0.5, g["u"] + g["w"] * 0.5, g["v"] - g["d"] * 0.5, g["v"] + g["d"] * 0.5)], fill=(170, 150, 120))
        else:
            d.polygon([P(p) for p in rect_l(Lx, h["u0"] + 3, h["u1"] - 3, 7, 18)], fill=(240, 120, 60))
            d.text(P(Lx(0, 10)), h["id"], fill=(0, 0, 0))
    for b in town["boxes"]:
        d.polygon([P(p) for p in b["poly"]], fill=(160, 160, 200))
    for k, cv in town["civic"].items():
        d.polygon([P(p) for p in cv["poly"]], outline=(200, 0, 200))
        d.text(P(cv["o"]), k, fill=(200, 0, 200))
    d.rectangle([P((-MS_HALF[0], MS_HALF[1]))[0], P((-MS_HALF[0], MS_HALF[1]))[1], P((MS_HALF[0], -MS_HALF[1]))[0], P((MS_HALF[0], -MS_HALF[1]))[1]], outline=(220, 0, 0), width=2)
    im.save(path)




def debug_ends(town):
    streets = town["streets"]
    for k, i in enumerate(town["order"]):
        s = streets[i]
        for end, p in (("a", s["pts"][0]), ("b", s["pts"][-1])):
            if s["j" + end] is None and not s["main_" + end]:
                x, z = world(*p)
                print("FREE %-24s %s at town (%.0f, %.0f) world (%.0f, %.0f)" % (s["name"], end, p[0], p[1], x, z))


# =====================================================================================
# GDScript output
# =====================================================================================

def slug(n):
    return "".join(ch if ch.isalnum() else "_" for ch in short_name(n).lower()).strip("_")


def r2(v):
    return round(float(v), 2)


def gd(v, ind=0):
    """Python data -> GDScript literal."""
    if isinstance(v, bool):
        return "true" if v else "false"
    if isinstance(v, int):
        return str(v)
    if isinstance(v, float):
        s = ("%.3f" % v).rstrip("0")
        return s + "0" if s.endswith(".") else s
    if isinstance(v, str):
        return json.dumps(v)
    if isinstance(v, (list, tuple)):
        return "[" + ", ".join(gd(x) for x in v) + "]"
    if isinstance(v, dict):
        return "{" + ", ".join("%s: %s" % (json.dumps(k), gd(x)) for k, x in v.items()) + "}"
    if v is None:
        return "null"
    raise TypeError(type(v))


def crossing(sa, sb):
    """Closest approach of two polylines (their junction point)."""
    best = None
    for p in resample(sa["pts"], 1.0):
        for a, b in zip(sb["pts"], sb["pts"][1:]):
            d, _, q = dist_seg(p, a, b)
            if best is None or d < best[0]:
                best = (d, ((p[0] + q[0]) * 0.5, (p[1] + q[1]) * 0.5))
    return best[1]


def along(s, p0, p1, step, skip_ends):
    """Points along street s between the projections of p0 and p1, every `step` m."""
    rs = resample(s["pts"], 1.0)

    def idx(p):
        return min(range(len(rs)), key=lambda i: math.dist(rs[i], p))
    i0, i1 = idx(p0), idx(p1)
    seg = rs[i0:i1 + 1] if i0 <= i1 else list(reversed(rs[i1:i0 + 1]))
    out = []
    k = skip_ends
    while k < len(seg) - skip_ends:
        out.append(seg[k])
        k += step
    return out


def emit(town, local, alpha, path):
    streets = town["streets"]
    order = town["order"]
    ids = {}
    seen = collections.Counter()
    for i in order:
        base = "t_" + slug(streets[i]["name"])
        seen[base] += 1
        ids[i] = base if seen[base] == 1 else "%s_%d" % (base, seen[base])
    by_name = collections.defaultdict(list)
    for i in order:
        by_name[streets[i]["name"]].append(i)

    def S(name, k=0):
        # Several chains can share a name now (the whole town): take the k-th nearest downtown.
        def near(i):
            return min(math.hypot(p[0], p[1]) for p in streets[i]["pts"])
        if name in by_name:
            return streets[sorted(by_name[name], key=near)[k]]
        hits = [i for i in order if base_name(streets[i]["name"]) == base_name(name)]
        return streets[sorted(hits, key=near)[k]]
    out_streets = []
    stops = collections.OrderedDict()
    for i in order:
        s = streets[i]
        a = {}
        b = {}
        if s["main_a"]:
            a = {"main": True}
        elif s["ja"] is not None:
            a = {"join": ids[s["ja"]]}
        if s["main_b"]:
            b = {"main": True}
        elif s["jb"] is not None:
            b = {"join": ids[s["jb"]]}
        pts = [[r2(p[0]), r2(p[1])] for p in s["pts"]]
        if s["main_b"] and not s["main_a"]:
            # Main Street ends are always the street's "a" end (fixed height there).
            pts.reverse()
            a, b = b, a
        out_streets.append({"id": ids[i], "name": short_name(s["name"]), "pts": pts, "a": a, "b": b,
                            "hw": s["hw_m"], "walk": s["walk_m"], "class": s["hw"], "lanes": s["lanes"], "centre": s["centre"],
                            "osm": s["osm"]})
        for end, p in (("a", pts[0]), ("b", pts[-1])):
            sp = out_streets[-1][end]
            if "join" in sp:
                key = (round(p[0], 0), round(p[1], 0))
                if key not in stops:
                    stops[key] = [p[0], p[1], [], [short_name(streets[[k for k in order if ids[k] == sp["join"]][0]]["name"])]]
                stops[key][2].append(ids[i])
                if short_name(s["name"]) not in stops[key][3]:
                    stops[key][3].append(short_name(s["name"]))
    # Gates to the road network: the northmost and southmost free street ends.
    free = []
    for st in out_streets:
        for end in ("a", "b"):
            if not st[end]:
                p = st["pts"][0] if end == "a" else st["pts"][-1]
                q = st["pts"][1] if end == "a" else st["pts"][-2]
                d = (p[0] - q[0], p[1] - q[1])
                L = math.hypot(*d)
                free.append((world(*p), st["id"], end, p, (r2(d[0] / L), r2(d[1] / L))))
    # Rochester Road leaves on N State St (north, toward the covered bridge), the road to
    # Roseburg on S State St (south): their free ends.
    def named(nm):
        return [f for f in free if [st for st in out_streets if st["id"] == f[1]][0]["name"] == short_name(nm)]
    north = min(named("North State Street") or free, key=lambda f: f[0][1])
    south = max(named("South State Street") or [f for f in free if f[1] != north[1]], key=lambda f: f[0][1])
    gates = {"north": {"street": north[1], "end": north[2], "p": north[3], "dir": list(north[4])},
             "south": {"street": south[1], "end": south[2], "p": south[3], "dir": list(south[4])}}
    # Houses.
    lots = []
    for h in town["specials"]:
        lots.append({"id": h["id"], "x": [r2(h["o"][0]), r2(h["o"][1])], "a": round(h["a"], 4), "u0": r2(h["u0"]), "u1": r2(h["u1"]),
                     "v0": 0.0, "v1": r2(h["v1"]), "kit": h["kit"], "seed": h["seed"], "enter": h["enter"], "street": short_name(h["street"]),
                     "osm": h["osm"], "walk": h["walk"]})
    k = 0
    for h in town["plain"]:
        hid = h["id"] or "h%d" % k
        k += 1
        g = h["garage"]
        lots.append({"id": hid, "x": [r2(h["o"][0]), r2(h["o"][1])], "a": round(h["a"], 4), "u0": r2(h["u0"]), "u1": r2(h["u1"]),
                     "v0": 0.0, "v1": r2(h["v1"]), "kit": h["kit"], "seed": h["seed"] % 100000, "enter": "", "street": short_name(h["street"]),
                     "osm": 0 if h["fill"] else h["osm"], "walk": h["walk"], "w": h["w"], "d": h["d"], "bu": h["bu"], "bv": h["bv"], "setback": h["setback"],
                     "garage": {"side": g["side"], "w": g["w"], "d": g["d"], "kind": g["kind"], "u": g["u"], "v": g["v"]}})
        if h.get("wings"):
            lots[-1]["wings"] = h["wings"]
    # Last check: a filled-in house whose body or garage (+ porch margin) touches another
    # house's is dropped (ids stay as they are).
    def parts(l):
        # As town_layout.local_footprints() (body + 0.6 m, + 1.8 m in front for the porch, garage + 0.3 m), + 0.25 m.
        Lx = lot_xf(l["x"], l["a"])
        out = [rect_l(Lx, l["bu"] - l["w"] / 2 - 0.85, l["bu"] + l["w"] / 2 + 0.85, l["bv"] - l["d"] / 2 - 2.05, l["bv"] + l["d"] / 2 + 0.85)]
        g = l["garage"]
        if g["kind"] and g["kind"] != "none":
            out.append(rect_l(Lx, g["u"] - g["w"] / 2 - 0.55, g["u"] + g["w"] / 2 + 0.55, g["v"] - g["d"] / 2 - 0.55, g["v"] + g["d"] / 2 + 0.55))
        return out
    planned = [l for l in lots if "w" in l]
    drop = set()
    for i, la in enumerate(planned):
        for lb in planned[i + 1:]:
            if la["id"] in drop or lb["id"] in drop or math.dist(la["x"], lb["x"]) > 60.0:
                continue
            if any(rects_overlap(pa, pb) for pa in parts(la) for pb in parts(lb)):
                def filler(l):
                    return l["osm"] == 0 and l["id"].startswith("h")
                victim = lb if filler(lb) else la if filler(la) else None
                if victim is not None:
                    drop.add(victim["id"])
    if drop:
        print("dropped overlapping filled-in houses:", sorted(drop))
    lots = [l for l in lots if l["id"] not in drop]
    boxes = []
    for b in town["boxes"]:
        lv = 1
        try:
            lv = max(1, min(3, int(float(b["levels"] or 1))))
        except ValueError:
            pass
        e0, e1 = b["e0"], b["e1"]
        hgt = {1: 4.6, 2: 7.6, 3: 10.6}[lv] + (1.5 if b["area"] > 900 else 0.0)
        boxes.append({"id": "box_%d" % b["osm"], "u": r2(b["c"][0]), "v": r2(b["c"][1]), "a": round(b["ang"], 4), "w": r2(e0), "d": r2(e1),
                      "h": hgt, "name": b["name"], "tag": b["tag"], "area": round(b["area"]),
                      "poly": [[r2(p[0]), r2(p[1])] for p in b["pts"]], "front": b["front"], "units": b["units"]})
    civic = {}
    cv = town["civic"]
    for name in ("school", "church", "fire"):
        if name in cv:
            for piece, p in cv[name]["pieces"].items():
                civic[piece] = {"u": p["u"], "v": p["v"], "a": p["a"]}
    if "park" in cv:
        o, a = cv["park"]["o"], cv["park"]["a"]
        Lx = lot_xf(o, a)
        home = Lx(0.0, 10.0)
        civic["park"] = {"home": [r2(home[0]), r2(home[1])], "a": round(a + math.pi, 4), "fence_r": 40.0}
        sh = Lx(24.5, 6.5)
        civic["shelter"] = {"u": r2(sh[0]), "v": r2(sh[1]), "a": round(a, 4)}
    # The hoop line: down Main Street's west block, round the Calapooia - 1st Ave - State block.
    cen_w = S("West Central Avenue")
    cal = S("North Calapooia Street")
    first = S("West 1st Avenue")
    state = S("North State Street")
    p_cs = crossing(cen_w, state)
    p_cc = crossing(cen_w, cal)
    p_1c = crossing(first, cal)
    p_1s = crossing(first, state)
    rings = []
    route = [(cen_w, (-50.0, 0.0), p_cc, 36), (cal, p_cc, p_1c, 36), (first, p_1c, p_1s, 36), (state, p_1s, p_cs, 36)]
    for s, a0, a1, step in route:
        for q in along(s, a0, a1, step, 10):
            rings.append([r2(q[0]), r2(q[1]), 3.0])
    rings[0][2] = 2.2
    # A dog walker on 1st Ave's sidewalk.
    wa = along(first, p_1c, p_1s, 1, 12)
    edge = first["hw_m"] + first["walk_m"] * 0.5
    t = (wa[-1][0] - wa[0][0], wa[-1][1] - wa[0][1])
    L = math.hypot(*t)
    nrm = (-t[1] / L, t[0] / L)
    walker = [[r2(wa[0][0] + nrm[0] * edge), r2(wa[0][1] + nrm[1] * edge)], [r2(wa[-1][0] + nrm[0] * edge), r2(wa[-1][1] + nrm[1] * edge)]]
    # Traffic: the through route (Roseburg road -> south gate -> Main Street -> north gate -> Rochester Road).
    def sid(s):
        return [ids[i] for i in order if streets[i] is s][0]
    umpqua = S("Umpqua Street")
    cen_e = S("East Central Avenue")
    p_ue = crossing(cen_e, umpqua)
    s_state = S("South State Street")
    through_s = [[sid(s_state), gates["south"]["p"], [r2(p_cs[0]), r2(p_cs[1])]]]
    through_n = [[sid(state), [r2(p_cs[0]), r2(p_cs[1])], gates["north"]["p"]]]
    e1 = S("East 1st Avenue")
    cars = [[[sid(first), [r2(p_1c[0]), r2(p_1c[1])], [r2(p_1s[0]), r2(p_1s[1])]], [sid(e1), [r2(p_1s[0]), r2(p_1s[1])], [r2(e1["pts"][-1][0]), r2(e1["pts"][-1][1])] if math.dist(e1["pts"][-1], p_1s) > math.dist(e1["pts"][0], p_1s) else [r2(e1["pts"][0][0]), r2(e1["pts"][0][1])]]],
            [[sid(cal), [r2(p_cc[0]), r2(p_cc[1])], [r2(cal["pts"][-1][0]), r2(cal["pts"][-1][1])]]]]
    # Tiles: 80 m blocks for mesh merging, collision and "in town".
    pts = []
    for st in out_streets:
        pts += st["pts"]
    for l in lots:
        Lx = lot_xf(l["x"], l["a"])
        pts += [list(p) for p in rect_l(Lx, l["u0"], l["u1"], l["v0"], l["v1"])]
    for b in boxes:
        pts += [list(p) for p in rect_corners(b["u"], b["v"], b["a"], b["w"] * 0.5, b["d"] * 0.5)]
    for c in cv.values():
        pts += [list(p) for p in c["poly"]]
    T = 80.0
    tiles = {}
    for p in pts:
        key = (int(math.floor(p[0] / T)), int(math.floor(p[1] / T)))
        tiles[key] = True
    tl = [[k[0] * T, k[0] * T + T, k[1] * T, k[1] * T + T] for k in sorted(tiles)]
    us = [p[0] for p in pts]
    vs = [p[1] for p in pts]
    site = {"x": round(O_XZ[0], 3), "z": round(O_XZ[1], 3), "yaw": round(math.radians(YAW_DEG), 6), "theta_deg": THETA_DEG,
            "alpha_deg": round(math.degrees(alpha), 3), "u_ms": U_MS, "origin_latlon": local["origin_latlon"],
            "bounds": [r2(min(us)), r2(max(us)), r2(min(vs)), r2(max(vs))]}
    n_osm = sum(1 for l in lots if l["osm"]) + len(boxes)
    stats = {"streets": len(out_streets), "street_m": round(sum(plen(s["pts"]) for s in streets)), "houses": len(lots),
             "houses_from_osm": sum(1 for l in lots if l["osm"]), "boxes": len(boxes), "osm_buildings_used": n_osm}
    L = []
    L.append("extends RefCounted")
    L.append("## Sutherlin, Oregon, from OpenStreetMap: GENERATED by features/town/osm/osm_convert.py")
    L.append("## (do not edit by hand; edit the converter and re-run it).")
    L.append("## Map data (c) OpenStreetMap contributors, ODbL 1.0 (openstreetmap.org/copyright).")
    L.append("##")
    L.append("## Town frame (Sutherlin Main Street's frame, town_layout.gd): u along Central Ave")
    L.append("## (east), v toward the north, metres, 1:1 with the real town. SITE places it in")
    L.append("## the game: world = (x, 0, z) + Basis(UP, yaw) * (u, 0, -v).")
    L.append("")
    for name, val in (("SITE", site), ("STATS", stats), ("GATES", gates), ("CIVIC", civic), ("WALKER", walker),
                      ("TRAFFIC", {"south": through_s, "north": through_n, "cars": cars}), ("TILES", tl), ("RINGS", rings)):
        L.append("const %s := %s" % (name, gd(val)))
    L.append("")
    L.append("## Streets in commit order (a street comes after every street it joins).")
    L.append("const STREETS := [")
    for st in out_streets:
        L.append("\t%s," % gd(st))
    L.append("]")
    L.append("")
    L.append("## Junctions: [u, v, [ids of the approaches that stop], [names on the corner post]].")
    L.append("const STOPS := [")
    for st in stops.values():
        L.append("\t%s," % gd([r2(st[0]), r2(st[1]), st[2], st[3]]))
    L.append("]")
    L.append("")
    L.append("## Lots (lot frame: u' along the street, v' back from the back of the sidewalk, the")
    L.append("## house facing the street). x / a: the lot frame's origin and rotation in the town frame.")
    L.append("## w, d, bu, bv, setback, garage: the house from its OSM footprint (absent: the old")
    L.append("## town's lot, built from its seed exactly as before). osm: the OSM way (0: a filled lot).")
    L.append("const LOTS := [")
    for l in lots:
        L.append("\t%s," % gd(l))
    L.append("]")
    L.append("")
    L.append("## Other OSM buildings (shops, offices, warehouses): poly = the real outline (town frame, counter-clockwise),")
    L.append("## front = its street-side edge, units = storefronts [edge, t0, t1, name]; u, v, a, w, d: its oriented rectangle.")
    L.append("const BOXES := [")
    for b in boxes:
        L.append("\t%s," % gd(b))
    L.append("]")
    open(path, "w").write("\n".join(L) + "\n")
    print("wrote %s: %s" % (path, stats))
    print("gates", gates)


if __name__ == "__main__":
    town, local, alpha = main()
    emit(town, local, alpha, os.path.join(HERE, "sutherlin_osm.gd"))

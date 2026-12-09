"""Constants of the real game, as exported by godot/export_arena.gd (nothing is retyped here)."""
import json
import math
import os

HERE = os.path.dirname(os.path.abspath(__file__))
ARENA_JSON = os.path.join(HERE, "data", "arena.json")          # the gym; data/arena_<venue>.json for the others


def venue_json(venue):
    return ARENA_JSON if venue in ("", "gym") else os.path.join(HERE, "data", "arena_%s.json" % venue)


class Consts:
    def __init__(self, path=ARENA_JSON):
        with open(path) as f:
            d = json.load(f)
        self.raw = d
        self.f = d["fields"]
        self.rules = d["rules"]
        self.geo = d["geo"]
        for k, v in self.f.items():
            if isinstance(v, (int, float, bool)):
                setattr(self, k, float(v))
        self.com = self.f["com"]
        self.dt = 1.0 / 60.0
        self.max_thrust = self.mass * self.gravity * self.thrust_to_weight   # newtons, full power cell
        self.angle_max_tilt = math.radians(self.angle_max_tilt_deg)
        self.aim_max_tilt = math.radians(self.aim_max_tilt_deg)
        self.aim_yaw_rate = math.radians(self.aim_yaw_rate_deg)
        self.angle_max_rate = math.radians(self.angle_max_rate_deg)
        # hover_throttle(): the stick position (0..1) that carries the weight.
        self.hover_throttle = self.throttle_for(1.0 / self.thrust_to_weight)

    def throttle_for(self, needed):
        e = self.thrust_curve_expo
        if e < 0.001:
            return needed
        lin = 1.0 - e
        return (-lin + math.sqrt(lin * lin + 4.0 * e * needed)) / (2.0 * e)

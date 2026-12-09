"""Simple scripted pilots for the fast simulator: something for early learning to beat.

They are NOT ports of whoop.gd. They fly through the same six-output action
interface as the network (so the same sticks and the same flight model), with
privileged knowledge of the opponent while it is in sight and of where it was
last seen otherwise.

Styles: 0 passive (drifts about, never fires), 1 turret (aim mode, shoots when lined up),
2 strafer (aim mode, slides side to side and changes height between bursts),
3 chaser (flies at you nose-down / from below so the uptilted gun bears),
4 peeker (hides behind something, comes out to shoot, goes back; some hide for a long time),
5 camper (goes to a hiding place and waits there in aim mode, gun on where you were last seen).
"""
import math
import torch
import flight as F

N_STYLES = 6


class Bots:
    def __init__(self, env):
        self.env = env
        N, dev = env.N, env.dev
        self.dev = dev
        self.style = torch.zeros(N, dtype=torch.long, device=dev)
        self.skill = torch.ones(N, device=dev)            # 0 clumsy .. 1 sharp
        self.goal = torch.zeros(N, 3, device=dev)
        self.timer = torch.zeros(N, device=dev)
        self.phase = torch.zeros(N, dtype=torch.long, device=dev)     # peeker: 0 hide, 1 peek
        self.side = torch.ones(N, device=dev)
        self.aim_err = torch.zeros(N, 2, device=dev)
        self.range = torch.full((N,), 7.0, device=dev)
        self.patience = torch.zeros(N, device=dev)        # peekers and campers: how long they stay put
        self.omni = False
        # Yaw stick for a yaw rate: invert bf_rate by table.
        c = env.c
        x = torch.linspace(0, 1, 65, device=dev)
        self.yaw_tab = F.bf_rate(x, c.yaw_rc_rate, c.yaw_super_rate, c.yaw_expo)
        self.yaw_x = x

    def reset(self, idx, style=None):
        """New episode for whoops idx (N indices)."""
        k = idx.numel()
        if k == 0:
            return
        dev = self.dev
        if style is not None:
            self.style[idx] = style
        self.skill[idx] = torch.rand(k, device=dev)
        self.goal[idx] = self.env.s["p"][idx]
        self.timer[idx] = torch.rand(k, device=dev) * 2.0
        self.phase[idx] = 0
        self.side[idx] = torch.where(torch.rand(k, device=dev) < 0.5, 1.0, -1.0)
        self.aim_err[idx] = 0.0
        self.range[idx] = 4.0 + torch.rand(k, device=dev) * 14.0      # the owner fights from 13 to 19 m
        self.patience[idx] = torch.rand(k, device=dev)

    def _yaw_stick(self, rate):
        """Stick (signed, -1..1) that turns at `rate` rad/s outside aim mode."""
        a = rate.abs().clamp(max=float(self.yaw_tab[-1]))
        i = torch.searchsorted(self.yaw_tab, a.contiguous()).clamp(1, 64)
        lo, hi = self.yaw_tab[i - 1], self.yaw_tab[i]
        x = (i - 1 + (a - lo) / (hi - lo).clamp(min=1e-6)) / 64.0
        return torch.sign(rate) * x

    def act(self):
        """Actions (N, 6) for every whoop, as if each were a bot of its style."""
        env = self.env
        c, s = env.c, env.s
        N, dev = env.N, self.dev
        dt = env.cfg.act_every * c.dt
        p, v, R = s["p"], s["v"], s["R"]
        opp = env.opp
        los = env.los
        tgt = torch.where(los.unsqueeze(-1), p[opp], env.last_seen)
        if self.omni:
            tgt = p[opp]          # (the fallback navigator's stand-in knows where the opponent is)
        tv = v[opp] * los.unsqueeze(-1)
        st = self.style
        sk = self.skill
        self.timer -= dt
        # --- Aim point: lead a little, wander a little (worse with less skill).
        rel = tgt - p
        dist = rel.norm(dim=-1).clamp(min=1e-3)
        sigma = torch.deg2rad(1.0 + 5.0 * (1.0 - sk)) * torch.where(st >= 4, 0.35, 1.0)       # the cover players are the marksmen
        self.aim_err += -self.aim_err * 2.5 * dt + torch.randn(N, 2, device=dev) * (sigma * math.sqrt(5.0 * dt)).unsqueeze(-1)
        tof = dist / env.ball_speed
        at = tgt + tv * tof.unsqueeze(-1) * sk.unsqueeze(-1)
        at[:, 1] = at[:, 1] + 0.5 * env.ball_g * tof * tof          # an arcing ball: aim above by its drop
        ad = at - p
        ad = ad / ad.norm(dim=-1, keepdim=True).clamp(min=1e-6)
        want_yaw = torch.atan2(-ad[:, 0], -ad[:, 2]) + self.aim_err[:, 0]
        want_el = torch.asin(ad[:, 1].clamp(-1, 1)) + self.aim_err[:, 1]
        yaw = torch.atan2(R[:, 0, 2], R[:, 2, 2])
        gd = F.gun_dir(c, s)
        now_el = torch.asin(gd[:, 1].clamp(-1, 1))
        yaw_err = torch.remainder(want_yaw - yaw + math.pi, 2 * math.pi) - math.pi
        # --- Where to fly (a velocity wanted, world frame) and whether to hold aim mode.
        want = torch.zeros(N, 3, device=dev)
        aim = torch.zeros(N, dtype=torch.bool, device=dev)
        flat = rel.clone()
        flat[:, 1] = 0.0
        fdist = flat.norm(dim=-1).clamp(min=1e-3)
        fdir = flat / fdist.unsqueeze(-1)
        sidev = torch.stack([-fdir[:, 2], torch.zeros_like(fdist), fdir[:, 0]], -1)
        speed = 2.5 + 4.5 * sk
        # New goals when the timer runs out.
        due = self.timer <= 0.0
        rnd_goal = env.geo.rand_free(env.duel)
        # passive: wander between random free cells, slowly.
        m = st == 0
        self.goal = torch.where((m & due & (self.patience < 0.6)).unsqueeze(-1), rnd_goal, self.goal)       # the patient ones just hover where they are
        togo = self.goal - p
        gdist = togo.norm(dim=-1, keepdim=True).clamp(min=1e-3)
        gdirn = torch.where(gdist > 2.5, env.nav.toward(p, self.goal), togo / gdist)
        want = torch.where(m.unsqueeze(-1), togo / gdist * (gdist.clamp(max=2.0) * (0.3 + 1.2 * sk).unsqueeze(-1)), want)
        # turret: hold still in aim mode once it has a view; otherwise creep towards the last sighting, higher up.
        m = st == 1
        # Out of sight: follow the venue's shortest route (through the doors and stair wells) to the last sighting.
        route = env.nav.toward(p, tgt)
        creep = route * 3.0
        want = torch.where(m.unsqueeze(-1), torch.where(los.unsqueeze(-1), torch.zeros_like(want), creep), want)
        aim = aim | (m & los)
        # strafer: slide across the line of fire in aim mode; hop to a new height between spells.
        m = st == 2
        self.side = torch.where(m & due, -self.side, self.side)
        hop = (self.timer < 0.5) & m
        slide = sidev * (self.side * 2.0).unsqueeze(-1) + fdir * ((fdist - self.range) * 0.6).clamp(-2.0, 2.0).unsqueeze(-1)
        hopv = slide * 2.0 + torch.tensor([0.0, 1.0, 0.0], device=dev) * (self.side * 2.5).unsqueeze(-1)
        want = torch.where(m.unsqueeze(-1), torch.where(los.unsqueeze(-1), torch.where(hop.unsqueeze(-1), hopv, slide), creep), want)
        aim = aim | (m & los & ~hop)
        # chaser: get to standoff range and below, so the gun's uptilt bears without aim mode.
        m = st == 3
        below = tgt[:, 1] - fdist.clamp(max=self.range) * math.tan(c.cam_init_pitch) * 0.8
        vy = (below.clamp(min=0.6) - p[:, 1]).clamp(-3.0, 3.0) * 1.5
        along = ((fdist - self.range) * 1.2).clamp(-1.0, 1.0) * speed
        chase = fdir * along.unsqueeze(-1) + sidev * (self.side * 1.5).unsqueeze(-1)
        chase[:, 1] = vy
        chase = torch.where(los.unsqueeze(-1), chase, route * speed.unsqueeze(-1))
        want = torch.where(m.unsqueeze(-1), chase, want)
        self.side = torch.where(m & due, -self.side, self.side)
        # peeker: hide at a cover cell out of sight; come out towards the target to shoot; go back.
        m = st == 4
        camp = st == 5
        switch = (m | camp) & due
        self.phase = torch.where(switch & m, 1 - self.phase, self.phase)
        if switch.any():
            sw = switch.nonzero().squeeze(-1)
            cand = env.geo.rand_free(env.duel[sw], 8, cover=True)
            o = cand.reshape(-1, 3)
            dv = tgt[sw].unsqueeze(1).expand(-1, 8, -1).reshape(-1, 3) - o
            dn = dv.norm(dim=-1).clamp(min=1e-6)
            hidden = (env.geo.raycast(o, dv / dn.unsqueeze(-1), dn, env.duel[sw].repeat_interleave(8)) < dn - 1e-3).view(-1, 8)
            dd = (cand - p[sw].unsqueeze(1)).norm(dim=-1)
            score = torch.where(hidden, -dd, -dd - 100.0)
            best = self.goal.clone()
            best[sw] = cand[torch.arange(sw.numel(), device=dev), score.argmax(-1)]
            self.goal = torch.where((switch & (self.phase == 0)).unsqueeze(-1), best, self.goal)
        hide = (m & (self.phase == 0)) | camp
        peek = m & (self.phase == 1)
        want = torch.where(hide.unsqueeze(-1), gdirn * (gdist * 1.5).clamp(max=1.0) * speed.unsqueeze(-1), want)
        want = torch.where(peek.unsqueeze(-1), torch.where(los.unsqueeze(-1), sidev * (self.side * 0.8).unsqueeze(-1), creep * 1.6), want)
        aim = aim | (peek & los) | (camp & (gdist.squeeze(-1) < 1.5))
        new_t = torch.where(st == 0, 3.0 + 4.0 * torch.rand(N, device=dev), torch.where(st == 4, torch.where(self.phase == 0, 1.0 + 12.0 * self.patience ** 2, 2.0 + 1.5 * sk) + torch.rand(N, device=dev),
                            torch.where(st == 5, 6.0 + 20.0 * self.patience, 1.5 + 2.5 * torch.rand(N, device=dev))))
        self.timer = torch.where(due, new_t, self.timer)
        # --- Do not fly into things: steer off whatever the range fan sees close by (it is in the heading frame).
        rays = env.rays[:, :16]
        az = torch.arange(16, device=dev) * (math.pi / 8.0)
        close = (1.6 - rays).clamp(min=0.0)
        push_r = -(close * torch.sin(az)).sum(-1) * 0.75
        push_f = -(close * torch.cos(az)).sum(-1) * 0.75
        cyh, syh = torch.cos(yaw), torch.sin(yaw)
        # heading frame -> world: right = (cy, 0, -sy), forward = (-sy, 0, -cy)
        want[:, 0] += (push_r * cyh - push_f * syh) * 2.0
        want[:, 2] += (-push_r * syh - push_f * cyh) * 2.0
        want[:, 1] += ((1.2 - env.rays[:, 41]).clamp(min=0.0) - (1.2 - env.rays[:, 40]).clamp(min=0.0)) * 3.0
        # Blocked ahead on the way to something: go over it.
        fwd_blocked = (env.rays[:, 0] < 2.0) & (want.norm(dim=-1) > 1.0) & ~aim
        want[:, 1] += fwd_blocked.float() * 2.0
        # --- The sticks (as whoop.gd's _pilot(): a lean for the speed change wanted, a throttle for the climb).
        full = torch.where(aim, torch.full_like(yaw, c.aim_max_tilt), torch.full_like(yaw, c.angle_max_tilt))
        e = want - v
        hs = torch.sqrt(v[:, 0] ** 2 + v[:, 2] ** 2)
        kp = 1.0 + 1.5 * sk
        ff = (c.linear_drag + c.quadratic_drag * hs) * 0.8
        ax = e[:, 0] * kp + v[:, 0] * ff
        az_ = e[:, 2] * kp + v[:, 2] * ff
        c_pitch = -torch.atan2(-ax * syh - az_ * cyh, torch.full_like(ax, c.gravity))
        c_roll = -torch.atan2(ax * cyh - az_ * syh, torch.full_like(ax, c.gravity))
        # chaser firing on the move: the nose goes where the gun must point.
        gun_pitch = want_el - c.cam_init_pitch
        nose = (st == 3) & los & (dist < self.range + 4.0) & (p[:, 1] > 1.0)
        c_pitch = torch.where(nose, 0.3 * c_pitch + 0.7 * gun_pitch, c_pitch)
        most = full * torch.where(aim, torch.ones_like(sk), 0.55 + 0.4 * sk)
        tl = torch.sqrt(c_pitch ** 2 + c_roll ** 2).clamp(min=1e-6)
        scale = (most / tl).clamp(max=1.0)
        c_pitch, c_roll = c_pitch * scale, c_roll * scale
        lean = R[:, 1, 1].clamp(0.5, 1.0)
        thrust = ((c.gravity + e[:, 1].clamp(min=-1.6) * 3.0) / (c.thrust_to_weight * c.gravity) / lean).clamp(0.0, 1.0)
        thr_stick = F.throttle_for(c, thrust)
        hov = c.hover_throttle
        a_up = torch.where(thr_stick > hov, (thr_stick - hov) / (1.0 - hov), thr_stick / hov - 1.0)
        ymax = torch.where(aim, torch.full_like(yaw, c.aim_yaw_rate), torch.deg2rad(120.0 + 140.0 * sk))
        yaw_rate = (yaw_err * (3.0 + 5.0 * sk))
        yaw_rate = torch.maximum(torch.minimum(yaw_rate, ymax), -ymax)
        a_turn = torch.where(aim, yaw_rate / c.aim_yaw_rate, self._yaw_stick(yaw_rate))
        gim = ((want_el - now_el) * 6.0).clamp(-1.0, 1.0)
        a_fwd = -c_pitch / full
        a_right = -c_roll / full
        a3 = torch.where(aim, gim, a_up)
        # --- Trigger: in sight, in range, and the gun about on.
        cosang = (gd * ad).sum(-1).clamp(-1, 1)
        hold = torch.deg2rad(2.0 + 4.0 * (1.0 - sk)) + torch.atan2(torch.full_like(dist, 0.3), dist.clamp(min=1.0))
        fire = los & (st != 0) & (torch.acos(cosang) < hold) & (dist < 22.0)
        fire = fire & ~((st == 4) & (self.phase == 0))
        act = torch.stack([a_fwd, a_right, a_turn, a3, aim.float() * 2 - 1, fire.float() * 2 - 1], -1)
        return act

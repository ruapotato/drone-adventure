"""flight_model.gd, ported line by line to batched PyTorch.

State lives in a dict of tensors with leading dimension N (one row per whoop):
  p (N,3) body origin, v (N,3), R (N,3,3) body basis as columns [x y z],
  w (N,3) world angular velocity, mt (N,) motor_thrust, cam (N,) cam_pitch_add,
  wash_t (N,) propwash_time.
Sticks are the RAW pad axes the game reads (axis_throttle, axis_yaw, axis_pitch,
axis_roll in -1..1) plus the aim button, so a trajectory logged from the game
can be replayed exactly.
"""
import math
import torch


def deadzone(c, x):
    a = x.abs()
    return torch.where(a <= c.stick_deadzone, torch.zeros_like(x), torch.sign(x) * (a - c.stick_deadzone) / (1.0 - c.stick_deadzone))


def stick_for(c, x):
    """Inverse of deadzone(): the raw stick that reads as x after it."""
    a = x.abs().clamp(0.0, 1.0)
    return torch.where(a <= 0.0005, torch.zeros_like(x), torch.sign(x) * (c.stick_deadzone + a * (1.0 - c.stick_deadzone)))


def bf_rate(stick, rc_rate, super_rate, expo):
    a = stick.abs()
    command = stick * a * a * a * expo + stick * (1.0 - expo)
    if rc_rate > 2.0:
        rc_rate += 14.54 * (rc_rate - 2.0)
    rate = 200.0 * rc_rate * command
    if super_rate > 0.0:
        rate = rate / (1.0 - a * super_rate).clamp(0.01, 1.0)
    return rate * (math.pi / 180.0)


def thrust_curve(c, cmd):
    a = cmd.abs()
    return torch.sign(cmd) * a * (c.thrust_curve_expo * a + 1.0 - c.thrust_curve_expo)


def throttle_for(c, needed):
    e = c.thrust_curve_expo
    needed = needed.clamp(0.0, 1.0)
    lin = 1.0 - e
    return (-lin + torch.sqrt(lin * lin + 4.0 * e * needed)) / (2.0 * e)


def smoothstep(a, b, x):
    t = ((x - a) / (b - a)).clamp(0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)


def propwash(c, s):
    sink = -(s["v"] * s["R"][:, :, 1]).sum(-1)
    working = (s["mt"].abs() * c.thrust_to_weight).clamp(0.0, 1.0)
    return smoothstep(c.propwash_start_speed, c.propwash_full_speed, sink) * working


def run_motors(c, s, target, force):
    dt = c.dt
    target = target.clamp(-1.0, 1.0)
    mt = s["mt"]
    spool = torch.where(target.abs() < mt.abs(), torch.full_like(mt, c.motor_spool_down_time), torch.full_like(mt, c.motor_spool_up_time))
    mt = mt + (target - mt) * (1.0 - torch.exp(-dt / spool.clamp(min=0.001)))
    mt = torch.where(mt.abs() < 0.0005, torch.zeros_like(mt), mt)
    s["mt"] = mt
    wash = propwash(c, s)
    scale = s.get("thrust_scale", 1.0)
    return force + s["R"][:, :, 1] * (mt * c.max_thrust * scale * (1.0 - c.propwash_thrust_loss * wash)).unsqueeze(-1)


def mat_to_quat(M):
    """Rotation matrices (N,3,3) -> quaternions (x, y, z, w), as Godot's Basis.get_quaternion()."""
    m00, m11, m22 = M[:, 0, 0], M[:, 1, 1], M[:, 2, 2]
    tr = m00 + m11 + m22
    eps = 1e-12
    # Four candidates; pick the best conditioned.
    s0 = torch.sqrt((tr + 1.0).clamp(min=eps)) * 2.0
    q0 = torch.stack([(M[:, 2, 1] - M[:, 1, 2]) / s0, (M[:, 0, 2] - M[:, 2, 0]) / s0, (M[:, 1, 0] - M[:, 0, 1]) / s0, 0.25 * s0], -1)
    s1 = torch.sqrt((1.0 + m00 - m11 - m22).clamp(min=eps)) * 2.0
    q1 = torch.stack([0.25 * s1, (M[:, 0, 1] + M[:, 1, 0]) / s1, (M[:, 0, 2] + M[:, 2, 0]) / s1, (M[:, 2, 1] - M[:, 1, 2]) / s1], -1)
    s2 = torch.sqrt((1.0 + m11 - m00 - m22).clamp(min=eps)) * 2.0
    q2 = torch.stack([(M[:, 0, 1] + M[:, 1, 0]) / s2, 0.25 * s2, (M[:, 1, 2] + M[:, 2, 1]) / s2, (M[:, 0, 2] - M[:, 2, 0]) / s2], -1)
    s3 = torch.sqrt((1.0 + m22 - m00 - m11).clamp(min=eps)) * 2.0
    q3 = torch.stack([(M[:, 0, 2] + M[:, 2, 0]) / s3, (M[:, 1, 2] + M[:, 2, 1]) / s3, 0.25 * s3, (M[:, 1, 0] - M[:, 0, 1]) / s3], -1)
    c0 = (tr > 0).unsqueeze(-1)
    c1 = ((m00 > m11) & (m00 > m22)).unsqueeze(-1)
    c2 = (m11 > m22).unsqueeze(-1)
    return torch.where(c0, q0, torch.where(c1, q1, torch.where(c2, q2, q3)))


def orthonormalize(R):
    """Gram-Schmidt on the columns, as Basis.orthonormalized()."""
    x = R[:, :, 0]
    y = R[:, :, 1]
    z = R[:, :, 2]
    x = x / x.norm(dim=-1, keepdim=True)
    y = y - x * (x * y).sum(-1, keepdim=True)
    y = y / y.norm(dim=-1, keepdim=True)
    z = z - x * (x * z).sum(-1, keepdim=True) - y * (y * z).sum(-1, keepdim=True)
    z = z / z.norm(dim=-1, keepdim=True)
    return torch.stack([x, y, z], -1)


def level_rates(c, R, pitch_angle, roll_angle, yaw_rate):
    b = R
    fwd = -b[:, :, 2].clone()
    fwd[:, 1] = 0.0
    alt = b[:, :, 1] * torch.sign(b[:, 1, 2]).unsqueeze(-1)
    alt = alt.clone()
    alt[:, 1] = 0.0
    fwd = torch.where((fwd.norm(dim=-1) < 0.2).unsqueeze(-1), alt, fwd)
    dflt = torch.zeros_like(fwd)
    dflt[:, 2] = -1.0
    fwd = torch.where((fwd.norm(dim=-1) < 0.001).unsqueeze(-1), dflt, fwd)
    fwd = fwd / fwd.norm(dim=-1, keepdim=True)
    # Basis.looking_at(fwd, UP): z = -fwd, x = UP x z, y = z x x.
    z = -fwd
    x = torch.stack([z[:, 2], torch.zeros_like(z[:, 0]), -z[:, 0]], -1)
    x = x / x.norm(dim=-1, keepdim=True)
    y = torch.cross(z, x, dim=-1)
    L = torch.stack([x, y, z], -1)
    # Basis.from_euler((p, 0, r)) in Godot's YXZ order = Rx(p) * Rz(r).
    cp, sp = torch.cos(pitch_angle), torch.sin(pitch_angle)
    cr, sr = torch.cos(roll_angle), torch.sin(roll_angle)
    zero = torch.zeros_like(cp)
    E = torch.stack([
        torch.stack([cr, -sr, zero], -1),
        torch.stack([cp * sr, cp * cr, -sp], -1),
        torch.stack([sp * sr, sp * cr, cp], -1)], -2)
    wanted = L @ E
    q = mat_to_quat(b.transpose(1, 2) @ wanted)
    q = torch.where((q[:, 3] < 0).unsqueeze(-1), -q, q)
    axis = q[:, :3]
    n = axis.norm(dim=-1, keepdim=True)
    ang = 2.0 * torch.acos(q[:, 3].clamp(-1.0, 1.0))
    rates = axis / n.clamp(min=1e-9) * (ang * c.angle_level_gain).unsqueeze(-1)
    rates = rates * (n > 0.00001)
    rates = rates.clone()
    rates[:, 1] = 0.0
    ln = rates.norm(dim=-1, keepdim=True)
    rates = torch.where(ln > c.angle_max_rate, rates * (c.angle_max_rate / ln.clamp(min=1e-9)), rates)
    rates = rates.clone()
    rates[:, 1] = yaw_rate
    return rates


def run_attitude(c, s, body_rates, engaged, ground):
    dt = c.dt
    wash = propwash(c, s)
    s["wash_t"] = torch.where(wash > 0, s["wash_t"] + dt, s["wash_t"])
    t = s["wash_t"]
    wobble = math.radians(c.propwash_wobble_deg) * wash * s.get("wobble_scale", 1.0)
    br = body_rates.clone()
    br[:, 0] = br[:, 0] + wobble * (torch.sin(t * 46.0) + 0.5 * torch.sin(t * 71.0 + 1.3)) / 1.5
    br[:, 2] = br[:, 2] + wobble * (torch.sin(t * 41.0 + 2.1) + 0.5 * torch.sin(t * 83.0)) / 1.5
    wanted = (s["R"] @ br.unsqueeze(-1)).squeeze(-1)
    k = 1.0 - math.exp(-dt / max(c.rate_response_time, 0.001))
    w_on = s["w"] + (wanted - s["w"]) * k
    # Motors idle on the ground (or in the air with the sticks alone and "landed"):
    # the game settles the frame flat / lets it tumble; here it just damps.
    damp = torch.where(ground, torch.full_like(wash, math.exp(-dt * 8.0)), torch.full_like(wash, math.exp(-dt * 3.0)))
    w_off = s["w"] * damp.unsqueeze(-1)
    s["w"] = torch.where(engaged.unsqueeze(-1), w_on, w_off)


def flight_step(c, s, axes, aim, ground=None):
    """One physics tick of airframe.gd's _step(): returns the force (N,3) to integrate.
    axes: (N,4) raw axis_throttle, axis_yaw, axis_pitch, axis_roll. aim: (N,) bool.
    ground: (N,) bool, something solid just under the frame. Updates mt, w, cam, wash_t."""
    N = axes.shape[0]
    dev = axes.device
    if ground is None:
        ground = torch.zeros(N, dtype=torch.bool, device=dev)
    m = c.mass
    v = s["v"]
    # add_wind_push
    speed = v.norm(dim=-1, keepdim=True)
    drag = (c.linear_drag + c.quadratic_drag * s.get("drag_scale", 1.0) * speed) * m
    down = v[:, 1:2].clamp(max=0.0)
    downv = torch.cat([torch.zeros_like(down), down, torch.zeros_like(down)], -1)
    horizontal = v - downv
    force = (-horizontal * drag - downv * drag * c.fall_drag_scale) * (speed >= 0.001)
    R = orthonormalize(s["R"])
    d_thr = deadzone(c, axes[:, 0])
    d_yaw = deadzone(c, axes[:, 1])
    d_pitch = deadzone(c, axes[:, 2])
    d_roll = deadzone(c, axes[:, 3])
    # ---- fly_step (zero-centred throttle)
    up = -d_thr
    thr_cmd = torch.where(up < 0, up * c.reverse_thrust_fraction, up)
    fly_target = thrust_curve(c, thr_cmd)
    # ---- aim_step
    up_amount = s["R"][:, 1, 1]
    lift = m * (c.gravity - v[:, 1] * c.aim_climb_damping)
    aim_target = torch.where(up_amount > 0, (lift / up_amount.clamp(min=0.3) / (c.max_thrust * s.get("thrust_scale", 1.0))).clamp(0.0, 1.0), torch.zeros_like(lift))
    force = run_motors(c, s, torch.where(aim, aim_target, fly_target), force)
    landed = (v.norm(dim=-1) < 1.0) & (s["mt"].abs() * c.thrust_to_weight < 0.5) & ground
    yaw_fly = bf_rate(-d_yaw, c.yaw_rc_rate, c.yaw_super_rate, c.yaw_expo)
    rp = bf_rate(d_pitch, c.roll_pitch_rc_rate, c.roll_pitch_super_rate, c.roll_pitch_expo)
    rr = bf_rate(-d_roll, c.roll_pitch_rc_rate, c.roll_pitch_super_rate, c.roll_pitch_expo)
    rate_len = torch.sqrt(yaw_fly * yaw_fly + rp * rp + rr * rr)
    pitch_fly = d_pitch * c.angle_max_tilt
    roll_fly = -d_roll * c.angle_max_tilt
    idle = (rate_len < 0.01) & (thr_cmd.abs() < 0.02) & (pitch_fly == 0) & (roll_fly == 0)
    pitch_a = torch.where(aim, d_thr * c.aim_max_tilt, pitch_fly)
    roll_a = torch.where(aim, -d_yaw * c.aim_max_tilt, roll_fly)
    yaw_r = torch.where(aim, -d_roll * c.aim_yaw_rate, yaw_fly)
    rates = level_rates(c, R, pitch_a, roll_a, yaw_r)
    engaged = aim | ~(landed & idle)
    run_attitude(c, s, rates, engaged, ground)
    # Aim mode: position hold with the strafe stick centred.
    strafe = torch.sqrt(d_thr * d_thr + d_yaw * d_yaw)
    hold = 1.0 - (strafe * 4.0).clamp(0.0, 1.0)
    hv = v.clone()
    hv[:, 1] = 0.0
    force = force + (-hv * m * c.aim_drift_brake * hold.unsqueeze(-1)) * aim.unsqueeze(-1)
    cam = s["cam"] + d_pitch * c.dt * 2.5
    cam = torch.where(cam > 2 * math.pi, cam - 2 * math.pi, cam)
    cam = torch.where(-cam > 2 * math.pi, cam + 2 * math.pi, cam)
    s["cam"] = torch.where(aim, cam, torch.zeros_like(cam))
    return force


def rodrigues(rv):
    """Rotation matrices for rotation vectors (N,3)."""
    ang = rv.norm(dim=-1, keepdim=True)
    ax = rv / ang.clamp(min=1e-12)
    x, y, z = ax[:, 0], ax[:, 1], ax[:, 2]
    zero = torch.zeros_like(x)
    K = torch.stack([torch.stack([zero, -z, y], -1), torch.stack([z, zero, -x], -1), torch.stack([-y, x, zero], -1)], -2)
    s_ = torch.sin(ang).unsqueeze(-1)
    c_ = torch.cos(ang).unsqueeze(-1)
    eye = torch.eye(3, device=rv.device, dtype=rv.dtype).expand(rv.shape[0], 3, 3)
    return eye + s_ * K + (1.0 - c_) * (K @ K)


def integrate(c, s, force):
    """What Jolt does to a free body in one step: semi-implicit Euler about the centre of mass."""
    dt = c.dt
    com_l = torch.tensor(c.com, device=force.device, dtype=force.dtype)
    com = s["p"] + s["R"] @ com_l
    v = s["v"].clone()
    v[:, 1] = v[:, 1] - c.gravity * dt
    v = v + force / c.mass * dt
    com = com + v * dt
    R = rodrigues(s["w"] * dt) @ s["R"]
    s["v"] = v
    s["R"] = R
    s["p"] = com - R @ com_l


def gun_dir(c, s):
    """airframe.gun_basis() * (0, 0, -1): along the FPV camera, cam_init_pitch + cam_pitch_add up from the nose."""
    a = c.cam_init_pitch + s["cam"]
    R = s["R"]
    return -R[:, :, 2] * torch.cos(a).unsqueeze(-1) + R[:, :, 1] * torch.sin(a).unsqueeze(-1)

#!/usr/bin/env python3
"""Steamworks bulk import for the achievements: 100 drawn icons + two CSVs.

Reads docs/steam_achievements.csv (made by features/achievements/
export_steam_docs.gd) and writes, to the folder given:
  2976630-achievements-definitions.csv, 2976630-achievements-localization.csv,
  <API_NAME>_ACHIEVED.png and <API_NAME>_UNACHIEVED.png (256 x 256).
Needs rsvg-convert and Pillow.   make_achievements.py <out folder>
"""
import csv, math, os, subprocess, sys
from concurrent.futures import ThreadPoolExecutor
from PIL import Image, ImageDraw, ImageEnhance

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
APP = "2976630"
CAT = {"Shooting": "#e0502f", "Tools": "#1f9f94", "Flying": "#2585cc", "Story": "#c98a12",
       "Showdowns": "#cf2f62", "The Hive": "#7a45cc", "Candy City": "#d6559f", "Town": "#2f9a58",
       "Animals": "#94683a", "Back Country": "#557f2c", "Hoops & Missions": "#d1781a",
       "Dogfight Arena": "#30408f", "Parts": "#3e7391", "Training": "#5b6478", "Silly": "#8f8a1c"}
W, K, Y, R, G, B, P, O, S = ("#ffffff", "#1d2130", "#ffd24d", "#ff5a5a", "#6fe08a",
                             "#6ec8ff", "#ff8ad1", "#a86b3c", "#b9c2d0")

def c(x, y, r, f=W): return f'<circle cx="{x}" cy="{y}" r="{r}" fill="{f}"/>'
def e(x, y, a, b, f=W): return f'<ellipse cx="{x}" cy="{y}" rx="{a}" ry="{b}" fill="{f}"/>'
def r(x, y, w, h, f=W, q=6): return f'<rect x="{x}" y="{y}" width="{w}" height="{h}" rx="{q}" fill="{f}"/>'
def p(d, f=W): return f'<path d="{d}" fill="{f}"/>'
def l(d, w=10, f=W): return f'<path d="{d}" fill="none" stroke="{f}" stroke-width="{w}" stroke-linecap="round" stroke-linejoin="round"/>'
def o(x, y, q, w=10, f=W): return f'<circle cx="{x}" cy="{y}" r="{q}" fill="none" stroke="{f}" stroke-width="{w}"/>'
def t(s, x=128, y=150, z=60, f=W): return f'<text x="{x}" y="{y}" font-family="DejaVu Sans" font-weight="bold" font-size="{z}" text-anchor="middle" fill="{f}">{s}</text>'
def g(s, x=0, y=0, k=1.0, a=0): return f'<g transform="translate({x} {y}) rotate({a}) scale({k})">{s}</g>'   # s is drawn round (0, 0)
def star(x, y, q, f=Y, n=5, inner=0.45):
    a = [(x + math.sin(i * math.pi / n) * q * (1 if i % 2 == 0 else inner), y - math.cos(i * math.pi / n) * q * (1 if i % 2 == 0 else inner)) for i in range(2 * n)]
    return p("M" + "L".join(f"{u:.1f} {v:.1f}" for u, v in a) + "Z", f)

# --- Things several icons share, centred on (0, 0) ---------------------------------
def drone(x=128, y=128, k=1.0, f=W, a=0, eye=B):
    s = "".join(o(u, v, 27, 9, f) + l(f"M{u-16} {v}H{u+16}", 5, f) for u in (-38, 38) for v in (-34, 34))
    return g(s + r(-24, -34, 48, 68, f, 16) + c(0, -14, 12, K) + c(0, -14, 6, eye), x, y, k, a)
def ufo(x=128, y=128, k=1.0, f=S, a=0):
    return g(p("M-34 -8a34 34 0 0 1 68 0Z", B) + e(0, 4, 72, 20, f) + "".join(c(u, 6, 6, Y) for u in (-44, -15, 15, 44)), x, y, k, a)
def house(x=128, y=128, k=1.0, f=W): return g(p("M-70 -8L0 -66L70 -8Z", R) + r(-54, -10, 108, 72, f, 2), x, y, k)
def tower(x=128, y=128, k=1.0, f=W): return g(l("M-30 70L0 -50L30 70M-22 38H22M-14 6H14M-22 38L14 6M22 38L-14 6", 8, f) + c(0, -56, 10, R), x, y, k)
def wave(x, y, k=1.0, f=Y): return g(l("M24 -24a34 34 0 0 1 0 48M42 -42a60 60 0 0 1 0 84M-24 -24a34 34 0 0 0 0 48M-42 -42a60 60 0 0 0 0 84", 8, f), x, y, k)
def crystal(x=128, y=128, k=1.0, f=B): return g(p("M0 -64L34 -22L20 60H-20L-34 -22Z", f) + p("M0 -64L10 -18L0 60H-20L-34 -22Z", "#c9ecff"), x, y, k)
def cow(x=128, y=128, k=1.0): return g(e(-52, -20, 20, 11, W) + e(52, -20, 20, 11, W) + l("M-26 -44Q-38 -56 -34 -66M26 -44Q38 -56 34 -66", 9, Y) + e(0, 0, 42, 50, W) + p("M8 -48Q46 -40 40 0Q14 -6 8 -48Z", K) + e(0, 32, 36, 24, P) + c(-13, 32, 5, K) + c(13, 32, 5, K) + c(-17, -8, 6, K) + c(18, -8, 6, W), x, y, k)
def foot(x=128, y=128, k=1.0, f=O): return g(e(0, 22, 32, 48, f) + "".join(c(u, v, q, f) for u, v, q in ((-30, -36, 13), (-9, -46, 13), (12, -44, 12), (30, -32, 10))), x, y, k)
def bigfoot(x=128, y=128, k=1.0, f=O): return g(e(0, 0, 52, 58, f) + e(0, 8, 34, 34, "#e3b98c") + c(-13, 0, 6, K) + c(13, 0, 6, K) + l("M-14 22Q0 36 14 22", 6, K), x, y, k)
def heart(x, y, k=1.0, f=R): return g(p("M0 34C-60 -6 -34 -44 0 -16C34 -44 60 -6 0 34Z", f), x, y, k)
def crown(x=128, y=128, k=1.0, f=Y): return g(p("M-58 40L-66 -30L-30 4L0 -46L30 4L66 -30L58 40Z", f) + c(0, -50, 9, f) + c(-66, -34, 8, f) + c(66, -34, 8, f), x, y, k)
def flag(x=128, y=128, k=1.0, f=P): return g(l("M-36 66V-62", 10, W) + p("M-32 -60L58 -32L-32 -2Z", f), x, y, k)
def gummy(f, x=128, y=128, k=1.0): return g(c(-26, -54, 14, f) + c(26, -54, 14, f) + c(0, -34, 32, f) + e(0, 24, 38, 40, f) + c(-42, 8, 14, f) + c(42, 8, 14, f) + c(-24, 60, 16, f) + c(24, 60, 16, f) + c(-11, -38, 5, K) + c(11, -38, 5, K), x, y, k)
def lolli(f, x=128, y=128, k=1.0): return g(l("M0 10V80", 11, W) + c(0, -22, 48, f) + l("M0 -22a10 10 0 0 1 18 6a22 22 0 0 1 -40 0a30 30 0 0 1 58 -10", 7, W), x, y, k)
def bird(x=128, y=128, k=1.0): return g("".join(e(0, -46, 13, 36, f).replace("/>", f' transform="rotate({a})"/>') for a, f in ((-70, O), (-42, Y), (-14, O), (14, Y), (42, O), (70, Y))) + e(0, 16, 32, 38, "#6d4022") + c(0, -20, 18, "#8fb6d8") + p("M-7 -16H7L0 0Z", Y) + e(6, 2, 5, 11, R) + c(-7, -24, 4, K) + c(7, -24, 4, K), x, y, k)
def parcel(x=128, y=128, k=1.0): return g(r(-44, -36, 88, 72, "#d9a566", 5) + r(-9, -36, 18, 72, "#a8733a", 0), x, y, k)
def claw(x=128, y=80, k=1.0): return g(l("M0 -60V0M0 0L-32 26L-22 60M0 0L32 26L22 60", 11, W) + c(0, 0, 13, S), x, y, k)
def cap(x=128, y=128, k=1.0, f=O): return g(e(0, 26, 80, 17, f) + p("M-46 24Q-44 -44 -18 -36Q0 -26 18 -36Q44 -44 46 24Z", f) + r(-46, 6, 92, 13, K, 0), x, y, k)
def whoops(f1, f2): return drone(94, 132, .72, f1, -20) + drone(166, 124, .72, f2, 20)
def cross(x=128, y=128, k=1.0, f=W): return g(o(0, 0, 50, 10, f) + l("M0 -74V-28M0 28V74M-74 0H-28M28 0H74", 10, f) + c(0, 0, 8, R), x, y, k)
def bars(n, x=128, y=128): return "".join(r(x - 66 + i * 28, y + 50 - 22 * (i + 1), 20, 22 * (i + 1), G if i < n else "#00000055", 4) for i in range(5))
def pips(n): return "".join(star(128 + (i - (n - 1) / 2) * 34, 214, 15) for i in range(n))
def bang(x, y, q, f=Y): return star(x, y, q, f, 9, .55)
def cloud(x=128, y=150, k=1.0, f=W): return g(c(-38, 0, 28, f) + c(0, -16, 38, f) + c(40, 0, 28, f) + r(-62, 0, 126, 28, f, 14), x, y, k)
def motor(f=Y): return r(86, 116, 84, 62, f, 10) + r(74, 172, 108, 16, S, 6) + r(120, 74, 16, 44, S, 4) + "".join(r(97 + i * 24, 126, 13, 42, K, 4) for i in range(3)) + e(94, 74, 36, 9, W) + e(162, 74, 36, 9, W)

ICON = {
"HIP_SHOT_1": drone(k=.95) + bang(128, 62, 22) + pips(1),
"HIP_SHOT_3": drone(k=.95) + bang(66, 60, 24) + bang(128, 48, 26, R) + bang(190, 60, 24) + pips(3),
"SHARPSHOOTER_1": cross(y=118) + pips(1),
"SHARPSHOOTER_3": cross(y=118, f=Y) + pips(3),
"LONG_SHOT": l("M44 178L196 78", 9, S) + cross(186, 84, .6) + c(54, 172, 15, Y) + t("40 m", 158, 206, 42),
"UFO_KILL_1": ufo(y=112, a=-14) + c(92, 170, 14, S) + c(74, 194, 20, S) + c(112, 198, 12, S) + bang(162, 146, 24, R),
"UFO_KILL_25": ufo(128, 86, .8) + ufo(88, 134, .75) + ufo(172, 138, .75) + t("25", 128, 212, 50, Y),
"UFO_STREAK": ufo(76, 86, .6, a=-12) + ufo(178, 84, .6, a=12) + ufo(128, 134, .7) + t("x3", 128, 210, 52, Y),
"CLAW_FIRST": claw(128, 104, 1.0) + crystal(128, 176, .55),
"CLAW_CARRY": drone(128, 74, .62) + l("M128 96V142", 7) + parcel(128, 176, .85) + l("M34 150H66M26 176H66M34 202H66", 7, Y),
"CLAW_HANG": l("M128 38V74A22 22 0 1 0 150 96", 11, S) + drone(128, 150, .72) + p("M196 120L176 164H194L184 204L218 152H198L208 120Z", Y),
"CLAW_LEAD": drone(78, 78, .6) + l("M88 100Q110 170 160 146", 6, Y) + cow(174, 160, .75),
"CLAW_COW": c(128, 128, 88, "#6ec8ff66") + o(128, 128, 88, 7, B) + cow(128, 134, .95),
"PAINT_25": c(92, 100, 38, R) + c(160, 90, 28, Y) + c(152, 156, 42, B) + c(84, 170, 24, G) + c(126, 128, 18, P) + c(202, 124, 11, R) + c(56, 134, 9, Y) + c(112, 202, 10, B) + c(200, 192, 12, G),
"PAINT_BOSS": bigfoot(k=1.35) + c(96, 82, 26, B) + c(168, 150, 24, P) + c(150, 70, 14, Y) + c(88, 122, 9, B),
"SHOCK_TRIPLE": c(128, 124, 18, Y) + o(128, 124, 46, 9, Y) + o(128, 124, 80, 7, "#ffd24d99") + star(128, 48, 22, W) + star(58, 176, 22, W) + star(198, 176, 22, W),
"DARTS_FIRST": l("M48 196C70 90 130 200 160 116", 8, Y) + g(p("M0 -46L18 6H-18Z", W) + p("M-18 6L-32 34L0 20L32 34L18 6Z", R), 176, 88, 1.1, 24),
"DISTANCE_1KM": drone(128, 98, .8) + t("1 km", 128, 204, 54, Y),
"DISTANCE_MARATHON": l("M96 40L128 104L160 40", 20, R) + c(128, 146, 56, Y) + o(128, 146, 44, 5, O) + t("42", 128, 165, 50, K),
"TOP_SPEED": l("M52 168A80 80 0 1 1 204 168", 16) + l("M176 82A80 80 0 0 1 204 168", 16, R) + l("M128 146L176 104", 11, Y) + c(128, 146, 13, Y) + t("54", 128, 212, 40),
"PERFECT_LANDING": e(128, 184, 82, 22, Y) + e(128, 184, 58, 13, K) + drone(128, 116, .8) + l("M52 74V126M40 112L52 128L64 112M204 74V126M192 112L204 128L216 112", 7),
"LAND_MOTHERSHIP": ufo(128, 164, 1.25) + drone(128, 74, .6),
"HOUSE_FLYTHROUGH": house(128, 130, 1.1) + r(98, 128, 60, 44, K, 4) + l("M34 150H214M190 126L216 150L190 174", 11, Y),
"COVERED_BRIDGE": p("M36 104L128 44L220 104Z", R) + r(50, 102, 156, 82, W, 2) + p("M88 184V142A40 40 0 0 1 168 142V184Z", K) + drone(128, 152, .4, Y) + l("M30 192H226", 11, O),
"ACRO_TIME": o(128, 128, 74, 10, Y) + p("M186 66L214 98L172 104Z", Y) + drone(128, 128, .72, W, 180),
"ACT_1": tower(128, 132) + wave(128, 76, .9) + t("I", 206, 212, 48, Y),
"ACT_2": p("M36 196V146A92 92 0 0 1 220 146V196Z", S) + p("M74 196V156A54 54 0 0 1 182 156V196Z", K) + drone(128, 160, .48) + t("II", 128, 90, 40, K),
"ACT_3": cloud(128, 170, 1.2) + r(92, 88, 24, 62, P, 3) + r(120, 62, 28, 88, B, 3) + r(152, 98, 22, 52, Y, 3) + t("III", 206, 66, 40, Y),
"FIRST_RELAY": tower(128, 136, 1.1) + wave(128, 74, 1.0, G),
"CLOUD_MAST": cloud(128, 182, 1.2) + tower(128, 104, .9) + wave(128, 52, .6),
"ALL_RELAYS": l("M60 184L92 90L152 132L200 66M92 90L176 194L152 132L60 184", 6, Y) + "".join(c(x, y, 17, G) + c(x, y, 7, W) for x, y in ((60, 184), (92, 90), (152, 132), (200, 66), (176, 194))),
"MOTHERSHIP_DOWN": ufo(128, 116, 1.15, a=-24) + l("M34 192H222", 12, O) + c(180, 162, 15, S) + c(202, 140, 11, S) + bang(78, 172, 26, R),
"QUEEN_DOWN": crown(128, 134, 1.25) + l("M130 72L116 110L140 132L122 184", 9, K),
"THE_END": "".join(l(f"M{x+q*.35*math.cos(a):.0f} {y+q*.35*math.sin(a):.0f}L{x+q*math.cos(a):.0f} {y+q*math.sin(a):.0f}", 7, f) for x, y, q, f in ((92, 92, 50, Y), (178, 76, 38, P), (172, 160, 34, B)) for a in [i * math.pi / 4 for i in range(8)]) + drone(82, 186, .5),
"POSTGAME_ALL": r(66, 176, 124, 28, S, 3) + r(88, 146, 80, 32, W, 3) + drone(128, 96, .8, Y, -12),
"BOSS_RIVAL_RACE": flag(116, 132, 1.15) + t("1", 118, 118, 36, K),
"BOSS_CHOPPER": e(108, 126, 54, 36, W) + p("M150 112L226 104V122L152 142Z", W) + e(88, 118, 24, 18, B) + l("M108 90V72M36 70H182", 9, S) + l("M66 182H154M88 160V180M132 160V180", 8, S) + o(224, 108, 15, 6, Y) + t("zZ", 194, 66, 38, Y),
"BOSS_RIVAL_DUEL": whoops(P, W) + bang(128, 66, 24) + l("M128 176V214", 9, Y),
"BOSS_GUMBERT": c(128, 98, 58, "#d8f1ff") + "".join(c(x, y, 14, f) for x, y, f in ((102, 90, R), (132, 74, Y), (158, 98, B), (108, 124, G), (138, 122, P), (128, 98, O))) + r(82, 152, 92, 56, R, 8) + c(128, 178, 15, Y) + r(104, 34, 48, 15, R, 5),
"BOSS_HAROLD": bigfoot(112, 142, 1.1) + l("M172 164Q208 140 198 88", 24, O) + c(198, 76, 21, "#e3b98c") + l("M224 58L234 46M228 82H242", 6, Y),
"BOSS_RIVAL_FINAL": l("M60 208V48", 10) + "".join(r(64 + i * 26, 52 + j * 26, 26, 26, W if (i + j) % 2 else K, 0) for i in range(5) for j in range(4)),
"JINX_FIRST_TRY": flag(100, 132, 1.0) + star(176, 146, 40) + t("1st", 176, 156, 24, K),
"BOSS_FLAWLESS": drone(128, 140, .95) + star(66, 66, 24, Y, 4, .3) + star(196, 72, 30, Y, 4, .3) + star(206, 188, 20, Y, 4, .3),
"HAROLD_GENTLE": bigfoot(128, 146, 1.2) + heart(188, 74, .95),
"GUMBERT_BUBBLE": claw(128, 84, .9) + c(128, 172, 42, P) + c(113, 156, 11, W),
"RESCUE_1": l("M66 64V192M98 64V192M66 64H190M66 192H190", 11, S) + l("M190 64L224 84V212L190 192", 9, S) + c(150, 116, 19, Y) + p("M124 188Q124 142 150 142Q176 142 176 188Z", Y),
"RESCUE_ALL": "".join(c(x, y, 15, f) + p(f"M{x-20} {y+50}Q{x-20} {y+18} {x} {y+18}Q{x+20} {y+18} {x+20} {y+50}Z", f) for x, y, f in ((66, 82, B), (108, 68, Y), (150, 68, G), (192, 82, P), (46, 146, R), (210, 146, W))) + cow(98, 178, .5) + cow(160, 178, .5),
"HIVE_FINDS_ALL": p("M36 98L128 44L220 98Z", W) + "".join(r(56 + i * 40, 104, 20, 72, W, 2) for i in range(4)) + r(40, 180, 176, 20, W, 3) + c(128, 78, 11, G),
"SIGNAL_LOCK_1": o(128, 128, 80, 13, P) + e(128, 128, 60, 60, "#ff8ad155") + l("M128 78V178M82 106Q128 128 174 106M82 150Q128 128 174 150", 6, P) + drone(128, 128, .5),
"SIGNAL_LOCKS_ALL": bars(5, 128, 142),
"RIVAL_GUS": gummy(G, k=1.15), "RIVAL_SOUR": gummy(Y, 128, 136, 1.1) + l("M108 78L124 88M148 78L132 88", 6, K),
"RIVAL_PROBE7": lolli("#ff5fb4", 112, 122, 1.0) + t("7", 198, 196, 64, Y),
"RIVAL_FIZZ": lolli("#3f8fe8", 128, 138, 1.0) + p("M64 62L128 34L192 62L128 90Z", K) + l("M188 64V100", 6, Y),
"JAWBREAKER": c(128, 128, 78, R) + c(128, 128, 60, W) + c(128, 128, 42, B) + c(128, 128, 24, Y) + l("M132 46L112 92L146 122L118 160L138 208", 9, K),
"CANDY_SMASH": g(lolli(P, 0, 0), 104, 116, .95, -18) + bang(178, 86, 30) + p("M170 146L206 156L182 180Z", P) + p("M150 190L172 206L146 214Z", W) + c(212, 128, 8, B),
"GLONK_JOBS_ALL": r(52, 60, 152, 104, W, 6) + l("M76 88H180M76 110H180M76 132H132", 7, S) + p("M150 156L142 214L168 196L194 214L186 156Z", R) + c(168, 152, 26, G) + c(160, 148, 4, K) + c(176, 148, 4, K),
"CLOAK": p("M128 42Q82 66 58 202Q92 184 128 202Q164 184 198 202Q174 66 128 42Z", P) + "".join(c(x, y, 5, W) for x, y in ((104, 124), (150, 118), (92, 160), (128, 158), (164, 164), (130, 90))) + c(128, 78, 13, Y),
"CANDY_FIND_1": g(p("M-44 0L-80 -30V30Z", Y) + p("M44 0L80 -30V30Z", Y) + c(0, 0, 46, R) + l("M-24 -24Q6 0 -18 30M12 -36Q34 0 10 36", 8, W), 128, 128, 1.0, -18),
"CANDY_FIND_90": r(80, 48, 96, 24, R, 6) + r(66, 72, 124, 134, "#d8f1ff", 20) + "".join(c(x, y, 16, f) for x, y, f in ((92, 182, R), (126, 184, Y), (162, 182, B), (106, 152, G), (144, 152, P), (124, 122, O), (164, 122, R), (90, 122, B))),
"CANDY_FIND_ALL": crown(128, 104, 1.15) + "".join(c(x, 178, 17, f) for x, f in ((72, R), (109, B), (147, G), (184, P))),
"WANTED_1": star(128, 130, 82) + c(128, 134, 25, K),
"WANTED_5": "".join(star(x, y, 32) for x, y in ((128, 66), (62, 112), (194, 112), (88, 184), (168, 184))) + drone(128, 130, .42),
"ESCAPE_SHERIFF": cap(128, 122, 1.15) + star(128, 104, 17) + l("M46 194H150M70 214H196", 8, S),
"MET_SALUTE_KID": c(118, 118, 46, "#f2c79b") + p("M70 106Q74 58 118 58Q162 58 166 106Z", B) + r(66, 98, 118, 13, K, 5) + c(104, 124, 5, K) + c(134, 124, 5, K) + l("M104 142Q118 154 132 142", 5, K) + p("M66 208Q72 166 118 166Q166 166 172 208Z", B) + l("M176 206L212 152L166 98", 17, "#f2c79b"),
"MET_SLEEPWALKER": p("M172 40a54 54 0 1 0 40 78a44 44 0 0 1 -40 -78Z", Y) + p("M62 142L112 62L132 142Z", R) + c(112, 58, 11, W) + c(98, 162, 34, "#f2c79b") + l("M80 160H94M104 160H118", 5, K) + t("zZ", 170, 200, 44),
"MET_HAT_MAN": g(cap(), 26, -30, 1.0, 14).replace("translate(128 128)", "translate(118 108)") + c(98, 192, 26, "#f2c79b") + l("M150 180Q186 162 214 178M160 206Q190 194 210 206", 7, W),
"TOWN_ODDITY_1": o(112, 108, 50, 14) + l("M150 146L200 198", 20, O) + t("?", 112, 134, 70, Y),
"TOWN_ODDITY_100": r(58, 70, 54, 92, K, 14) + r(144, 70, 54, 92, K, 14) + c(85, 162, 38, W) + c(171, 162, 38, W) + c(85, 162, 25, B) + c(171, 162, 25, B) + r(108, 92, 40, 28, S, 4) + t("100", 128, 58, 36, Y),
"TOWN_ODDITY_ALL": o(88, 100, 38, 19, Y) + l("M116 128L194 206M160 172L184 148M180 192L202 170", 17, Y),
"TOWER_TOP": tower(128, 146, 1.05) + r(78, 76, 100, 15, Y, 3) + drone(128, 46, .45),
"VEHICLE_RIDE": p("M40 172V138H98L118 104H172L186 138H216V172Z", R) + p("M116 138L128 116H164L172 138Z", B) + c(82, 176, 21, K) + c(178, 176, 21, K) + c(82, 176, 9, S) + c(178, 176, 9, S) + drone(144, 74, .5),
"TURKEY_MOB": bird(72, 98, .72) + bird(184, 98, .72) + bird(128, 156, .95) + t("!", 128, 66, 54, R),
"BEAR_SWAT": foot(116, 142, 1.35, K) + l("M184 62L212 40M196 96L228 88M170 44L178 24", 9, Y),
"WHITE_STAG": l("M104 92Q58 80 62 36M80 72L50 62M152 92Q198 80 194 36M176 72L206 62", 10) + p("M98 90H158L148 178Q128 210 108 178Z", W) + e(80, 104, 22, 10, W) + e(176, 104, 22, 10, W) + c(112, 122, 6, K) + c(144, 122, 6, K) + e(128, 184, 11, 8, K),
"DUCHESS_LICK": cow(128, 112, 1.2) + p("M112 162H146V200A17 17 0 0 1 112 200Z", R),
"TURKEY_FRIEND": bird(112, 146, 1.2) + heart(194, 76, .85),
"WILDS_FIND_1": r(120, 60, 16, 148, O, 3) + p("M64 70H176L204 94L176 118H64Z", W) + p("M192 130H92L66 152L92 174H192Z", Y) + t("?", 120, 109, 38, K),
"WILDS_FIND_100": l("M98 66Q98 38 128 38Q158 38 158 66", 11, O) + r(70, 62, 116, 142, R, 26) + r(86, 128, 84, 58, Y, 10) + t("100", 128, 168, 32, K) + r(86, 92, 84, 13, K, 4),
"WILDS_FIND_ALL": cap(128, 134, 1.2) + p("M128 60L152 106H104Z", G) + p("M128 82L158 124H98Z", G),
"BALLOON_RIDE": "".join(l(f"M{x} {y}L128 166", 4, S) + e(x, y, 24, 29, f) for x, y, f in ((76, 86, R), (180, 86, B), (106, 60, Y), (150, 60, G), (128, 94, P))) + l("M104 156V208M104 184H152V208M152 184", 11),
"BALLOONS_POPPED": bang(128, 104, 66, R) + bang(128, 104, 34, Y) + l("M128 166Q112 184 128 198T128 222", 6),
"METEORS": p("M40 40L148 92L92 148Z", Y) + p("M62 62L150 104L104 150Z", R) + c(152, 152, 50, S) + c(138, 142, 11, K) + c(170, 164, 15, K) + c(148, 180, 7, K),
"HOOP_TRAIL_1": e(128, 124, 60, 80, Y) + e(128, 124, 43, 62, "#8a4a08") + drone(128, 126, .6),
"DELIVERIES_10": parcel(112, 134, 1.4) + c(188, 184, 34, G) + t("10", 188, 198, 38, K),
"TIER4_PART": motor() + pips(4),
"TIER4_BUILD": drone(128, 112, 1.15, Y, 0, R) + pips(4),
"ARENA_WIN": whoops(Y, W) + pips(1),
"ARENA_FLAWLESS": drone(128, 146, 1.0) + '<ellipse cx="128" cy="62" rx="52" ry="15" fill="none" stroke="#ffd24d" stroke-width="10"/>',
"ARENA_3STAR": star(128, 88, 46) + star(76, 164, 42) + star(180, 164, 42),
"ARENA_SHARP": c(128, 128, 78, W) + c(128, 128, 58, R) + c(128, 128, 38, W) + c(128, 128, 18, R) + "".join(c(x, y, 8, Y) + o(x, y, 8, 3, K) for x, y in ((122, 120), (142, 134), (118, 146), (156, 104))),
"ARENA_KOS_100": drone(116, 122, .95, S, 24, K) + t("zZ", 192, 74, 44, Y) + t("100", 128, 222, 38),
"ARENA_VENUES": "".join(r(x, 70, 48, 122, f, 4) + c(x + 38, 134, 4, K) for x, f in ((46, O), (104, "#8a6ad0"), (162, G))) + l("M36 198H220", 9),
"ARENA_CHAMPION": o(76, 92, 24, 9, Y) + o(180, 92, 24, 9, Y) + p("M76 52H180V96Q176 146 128 150Q80 146 76 96Z", Y) + r(118, 146, 20, 32, Y, 0) + r(84, 176, 88, 26, O, 4) + star(128, 94, 27, W),
"ARENA_ALL_STARS": "".join(star(52 + i * 38 + (j % 2) * 19 - 9, 64 + j * 42, 15, (Y, W, B, P)[(i + j) % 4]) for i in range(5) for j in range(4)),
"ARENA_UNFAIR": g(l("M-76 0H76", 10, W), 128, 82, 1, 16) + l("M128 58V200M92 204H164", 11) + p("M22 98H88Q84 132 55 132Q26 132 22 98Z", S) + p("M166 144H236Q232 184 201 184Q170 184 166 144Z", Y) + l("M55 62L26 98M55 62L84 98M201 103L170 144M201 103L232 144", 4) + drone(201, 128, .3, R),
"TRAINING_DONE": p("M108 116Q70 74 20 84Q32 112 60 116Q46 124 40 132Q70 148 112 144Z", Y) + p("M148 116Q186 74 236 84Q224 112 196 116Q210 124 216 132Q186 148 144 144Z", Y) + drone(128, 130, .55),
"CRYSTAL_TONGUE": crystal(128, 122, 1.25) + c(114, 104, 7, K) + c(142, 104, 7, K) + l("M108 130H148", 6, K) + p("M118 132H142V160A12 12 0 0 1 118 160Z", R),
"DROWN_10": drone(128, 104, .8, W, 16) + p("M24 138Q50 118 76 138T128 138T180 138T232 138V216H24Z", "#2f7fd0cc") + "".join(o(x, y, q, 4) for x, y, q in ((84, 164, 8), (164, 172, 11), (120, 184, 6))),
"WINDOWS_25": r(56, 52, 144, 152, W, 4) + r(70, 66, 116, 124, B, 0) + p("M128 88L142 116L176 108L150 132L170 164L134 146L112 176L112 140L82 130L112 116Z", K) + l("M128 66V88M186 100L172 108M70 160L88 146M134 190V164", 4),
}

def render(job):
    path, svg = job
    subprocess.run(["rsvg-convert", "-w", "256", "-h", "256", "-o", path], input=svg.encode(), check=True)
    im = Image.open(path).convert("RGB")
    im.save(path)
    grey = ImageEnhance.Brightness(ImageEnhance.Contrast(im.convert("L")).enhance(.8)).enhance(.55)
    grey.convert("RGB").save(path.replace("_ACHIEVED", "_UNACHIEVED"))

def main():
    out = sys.argv[1]
    os.makedirs(out, exist_ok=True)
    rows = list(csv.DictReader(open(os.path.join(ROOT, "docs/steam_achievements.csv"), encoding="utf-8")))
    ids = [a["api_name"] for a in rows]
    assert len(set(ids)) == len(ids) <= 100, "Steam allows 100 achievements until the app is vetted"
    assert set(ids) == set(ICON), set(ids) ^ set(ICON)
    jobs = []
    for a in rows:
        col = CAT[a["category"]]
        jobs.append((os.path.join(out, a["api_name"] + "_ACHIEVED.png"),
            f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 256 256"><defs><radialGradient id="v" cy=".4" r=".75"><stop offset=".2" stop-color="#fff" stop-opacity=".22"/><stop offset="1" stop-color="#000" stop-opacity=".5"/></radialGradient>'
            '<filter id="s" x="-20%" y="-20%" width="140%" height="140%"><feDropShadow dx="0" dy="5" stdDeviation="4" flood-opacity=".45"/></filter></defs>'
            f'<rect width="256" height="256" fill="{col}"/><rect width="256" height="256" fill="url(#v)"/><rect x="5" y="5" width="246" height="246" fill="none" stroke="#fff" stroke-opacity=".35" stroke-width="6"/>'
            f'<g filter="url(#s)">{ICON[a["api_name"]]}</g></svg>'))
    with ThreadPoolExecutor(8) as ex:
        list(ex.map(render, jobs))
    with open(os.path.join(out, APP + "-achievements-definitions.csv"), "w", newline="", encoding="utf-8") as f:
        w = csv.writer(f)
        w.writerow(["api_name", "setid", "permission", "spoiler", "archived", "progress_stat_name", "progress_stat_min", "progress_stat_max"])
        for a in rows:
            w.writerow([a["api_name"], "", "Client", "true" if a["hidden"] == "1" else "false", "false", "", "", ""])
    with open(os.path.join(out, APP + "-achievements-localization.csv"), "w", newline="", encoding="utf-8") as f:
        w = csv.writer(f)
        w.writerow(["api_name", "field", "english"])
        for a in rows:
            w.writerow([a["api_name"], "name", a["display_name"]])
            w.writerow([a["api_name"], "description", a["description"]])
    print(len(rows), "achievements,", len(jobs) * 2, "icons ->", out)

if __name__ == "__main__":
    main()

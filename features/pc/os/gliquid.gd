# Drone Adventure
# Copyright (C) 2026 Tux Rocket Science contributors
# Copyright (C) 2026 Drone Adventure contributors
#
# This program is free software: you can redistribute it and/or modify
# it under the terms of the GNU General Public License as published by
# the Free Software Foundation, either version 3 of the License, or
# (at your option) any later version.
#
# This program is distributed in the hope that it will be useful,
# but WITHOUT ANY WARRANTY; without even the implied warranty of
# MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
# GNU General Public License for more details.
#
# You should have received a copy of the GNU General Public License
# along with this program.  If not, see <https://www.gnu.org/licenses/>.
#
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Adapted from Tux Rocket Science (same author), relicensed GPL-3.0 for
# Drone Adventure: scripts/os/gliquid.gd there, part of WhoopOS 95 here
# (features/pc). The machine behind it is machine.gd, in GDScript.
# gliquid.gd — a Liquid War clone: you do not command the fighters, only where
# they want to be.
#
# Liquid War's whole idea is that the controls are one point. You move a cursor;
# three hundred little fighters flow toward it, around walls, through each
# other, and wherever your fluid touches the enemy's, fighters get worn down and
# change sides. Nobody is issuing orders. The tactics come out of the shape of
# the map and the shape of the two blobs.
#
# The only clever part is how a fighter knows which way to go. Steering straight
# at the cursor walks the whole army into the nearest wall, so instead each side
# gets a distance field: a breadth-first flood from its cursor over the open
# cells, one integer per cell. A fighter then only has to look at its eight
# neighbours and step to the lowest number, which is a perfect shortest path
# around any obstacle for the cost of one flood per side per cursor move. That
# is the same trick the original used, and it is why the flow bends around a
# corner as a body instead of piling up on the wrong side of it.
#
# Everything is draw_rect, draw_line, draw_circle and draw_string, like the rest
# of the games here. The win tally lives in ~/.liquid, written through the
# machine's own shell, so `cat ~/.liquid` in the terminal agrees with the
# HUD.

extends Control

var mono: Font
var machine: Object = null

# The map is a fixed grid and the window is whatever size it is; everything
# below is in cell units and only the drawing knows about pixels. A resize
# therefore cannot disturb a match in progress.
const GW := 64
const GH := 40
const NCELL := GW * GH
const SIM_HZ := 30.0
var _sim_acc := 0.0
var _flood_turn := 0
const ARMY := 160                  # fighters per side (300 in the original; Steam Deck)
const MAXHP := 40.0
const REVIVE := 10.0               # hp a fighter is left with when it changes sides
const DPS := 26.0                  # damage per second, per attacker, capped below
const HEAL := 7.0                  # regeneration when nothing hostile is near
const SPEED := 9.0                 # cells / second
const ACCEL := 9.0
const SEP_R := 0.85                # cells; below this two fighters shove apart
const SEP_K := 26.0
const ATK_R := 0.9                 # cells; reach of a fighter
const FAR := 1 << 28               # BFS "unreachable"
const LIMIT := 180.0               # seconds; whoever is ahead at the bell wins
const TOP := 34.0                  # HUD strip
const FOOT := 16.0

# The eight neighbour offsets, and the same eight normalised, held as flat
# arrays. Everything in the per-fighter loop below is spelled out longhand --
# no _idx(), no _open(), no Vector2 built per neighbour -- because six hundred
# fighters times eight neighbours is five thousand calls a frame, and in
# GDScript the call overhead alone was costing more than the work inside.
const OX := [-1, 0, 1, -1, 1, -1, 0, 1]
const OY := [-1, -1, -1, 0, 0, 1, 1, 1]
const ONX := [-0.7071, 0.0, 0.7071, -1.0, 1.0, -0.7071, 0.0, 0.7071]
const ONY := [-0.7071, -1.0, -0.7071, 0.0, 0.0, 0.7071, 1.0, 0.7071]
# A fighter re-reads the flow field every third frame. The field is a map of
# where to walk, not a twitch reflex; at sixty frames a second nobody can see
# the fifty milliseconds, and it takes two thirds of the steering work away.
const FLOW_EVERY := 3
# An army converging on one cursor is not spread evenly: it bunches to eight or
# more fighters per cell, so the nine-bucket scan was walking seventy neighbours
# per fighter and the tick cost 20 ms. Two things fix that, and the second one
# is not just speed:
#   * shoving is sampled -- at most NEIGH_CAP fighters per bucket, on alternate
#     frames. A shove is a nudge; three neighbours give the same nudge as ten.
#   * fighting does not use the scan at all. It reads the per-cell head counts
#     built below. A cap on a scan is a cap in whatever order the buckets
#     happen to be linked, and with a global cap of twenty-four a fighter in a
#     packed blob spent its whole budget on its own side and never noticed the
#     enemy pressed against it -- two test matches ran a full 150 seconds with
#     not one fighter changing sides. Counts have no order to be biased by.
const NEIGH_EVERY := 2
const NEIGH_CAP := 3               # per bucket, not per fighter -- see below
const SEP_R2 := SEP_R * SEP_R
const ATK_R2 := ATK_R * ATK_R

const BG := Color("#f3f1ea")
const WALL := Color("#5c5750")
const WALL_TOP := Color("#7a746b")
const INK := Color("#2f2a24")
const FAINT := Color("#7d7468")
const C1 := Color("#2f6ea8")        # you
const C1_PALE := Color("#a9c4dc")
const C2 := Color("#b0512f")        # the computer
const C2_PALE := Color("#e0b09c")

# Parallel arrays rather than an array of dictionaries: six hundred fighters
# get touched several times a frame, and a dictionary lookup per field per
# fighter per frame is the difference between smooth and not.
var px := PackedFloat32Array()
var py := PackedFloat32Array()
var vx := PackedFloat32Array()
var vy := PackedFloat32Array()
var hp := PackedFloat32Array()
var team := PackedByteArray()
var dirx := PackedFloat32Array()   # the step this fighter last chose, kept between
var diry := PackedFloat32Array()   # refreshes (see FLOW_EVERY)
var frame := 0

# Neighbour lookup is a bucket grid, one bucket per map cell, held as an
# intrusive linked list: head[cell] is the first fighter in it and nxt[i] is the
# next. Rebuilding costs one pass over the fighters and every query touches nine
# cells. The alternative is comparing all six hundred against all six hundred,
# which is 360,000 distance tests a frame at sixty frames a second, and that is
# not a thing GDScript is going to do while also drawing.
var head := PackedInt32Array()
var nxt := PackedInt32Array()
var cnt0 := PackedInt32Array()     # fighters of each side per cell, rebuilt with
var cnt1 := PackedInt32Array()     # the buckets; this is what combat reads

var blocked := PackedByteArray()
var field0 := PackedInt32Array()   # distance-to-cursor flood, team 0
var field1 := PackedInt32Array()
var fcell := [-1, -1]              # cell each field was flooded from

var cursor := [Vector2.ZERO, Vector2.ZERO]
var pop := [0, 0]
var over := false
var winner := -1
var clock := 0.0
var wins := [0, 0]
var held := {}
var ai_t := 0.0
var ai_goal := Vector2.ZERO
var rng := RandomNumberGenerator.new()


func _ready() -> void:
	focus_mode = Control.FOCUS_ALL
	mouse_filter = Control.MOUSE_FILTER_STOP
	if mono == null:
		mono = preload("res://features/pc/os/uifont.gd").mono()
	rng.randomize()
	if machine:
		var t: String = machine.sh_on(0, "cat ~/.liquid")
		var p := t.strip_edges().split(" ", false)
		if p.size() >= 2 and p[0].is_valid_int() and p[1].is_valid_int():
			wins = [int(p[0]), int(p[1])]
	_new_game()
	set_process(true)


func take_focus() -> void:
	grab_focus()


# --------------------------------------------------------------------- map --

func _idx(cx: int, cy: int) -> int:
	return cy * GW + cx


func _open(cx: int, cy: int) -> bool:
	if cx < 0 or cy < 0 or cx >= GW or cy >= GH:
		return false
	return blocked[_idx(cx, cy)] == 0


# Rotationally symmetric obstacles: whatever is placed on the left half is
# placed again, turned 180 degrees, on the right. A Liquid War map that favours
# one side is just a bug you cannot see, and symmetry is a cheaper guarantee of
# fairness than any amount of playtesting.
func _make_map() -> void:
	for _try in range(24):
		blocked = PackedByteArray()
		blocked.resize(NCELL)
		blocked.fill(0)
		for x in range(GW):
			blocked[_idx(x, 0)] = 1
			blocked[_idx(x, GH - 1)] = 1
		for y in range(GH):
			blocked[_idx(0, y)] = 1
			blocked[_idx(GW - 1, y)] = 1
		for _b in range(rng.randi_range(5, 8)):
			var w := rng.randi_range(2, 4)
			var h := rng.randi_range(4, 14)
			if rng.randf() < 0.45:
				var s := w
				w = h
				h = s
			var bx := rng.randi_range(4, GW / 2 - w - 1)
			var by := rng.randi_range(2, GH - h - 2)
			for x in range(bx, bx + w):
				for y in range(by, by + h):
					blocked[_idx(x, y)] = 1
					blocked[_idx(GW - 1 - x, GH - 1 - y)] = 1
		# A clear pocket around each spawn, or the armies start inside a wall.
		for d in range(2):
			var c := _spawn_centre(d)
			for x in range(int(c.x) - 4, int(c.x) + 5):
				for y in range(int(c.y) - 4, int(c.y) + 5):
					if x > 0 and y > 0 and x < GW - 1 and y < GH - 1:
						blocked[_idx(x, y)] = 0
		# Reject any map where the two sides cannot reach each other: a match
		# that cannot be fought looks exactly like a frozen game.
		var probe := _flood(_cell_of(_spawn_centre(0)))
		if probe[_cell_of(_spawn_centre(1))] < FAR:
			return
	# Twenty-four tries failed, which means the generator is having a bad day.
	# An empty arena is a poor map but it is always playable.
	blocked.fill(0)
	for x in range(GW):
		blocked[_idx(x, 0)] = 1
		blocked[_idx(x, GH - 1)] = 1
	for y in range(GH):
		blocked[_idx(0, y)] = 1
		blocked[_idx(GW - 1, y)] = 1


func _spawn_centre(t: int) -> Vector2:
	return Vector2(7.5, GH * 0.5) if t == 0 else Vector2(GW - 8.5, GH * 0.5)


func _cell_of(p: Vector2) -> int:
	var cx := int(clamp(p.x, 0, GW - 1))
	var cy := int(clamp(p.y, 0, GH - 1))
	return _idx(cx, cy)


# Breadth-first flood over open cells from one start. Eight-way, but a diagonal
# is only allowed when both of its orthogonal neighbours are open, so nothing
# slips through the corner where two blocks touch.
func _flood(start: int) -> PackedInt32Array:
	var d := PackedInt32Array()
	d.resize(NCELL)
	d.fill(FAR)
	if blocked[start] == 1:
		# Cursor parked in a wall: flood from the nearest open cell instead, so
		# the army still has somewhere to go.
		var best := -1
		var bd := 1 << 30
		var sx := start % GW
		var sy := start / GW
		for i in range(NCELL):
			if blocked[i] == 0:
				var dx := i % GW - sx
				var dy := i / GW - sy
				var q := dx * dx + dy * dy
				if q < bd:
					bd = q
					best = i
		if best < 0:
			return d
		start = best
	# Drone Adventure: the neighbours of every cell are worked out once per
	# map (_nb, rebuilt when `blocked` changes), so the flood's inner loop is
	# a table lookup -- several times cheaper in GDScript than the bounds
	# and corner tests it used to repeat for every cell of every flood.
	if _nb_src != blocked:
		_build_nb()
	var q2 := PackedInt32Array()
	q2.resize(NCELL)
	q2[0] = start
	var qn := 1
	d[start] = 0
	var qi := 0
	var nb := _nb
	while qi < qn:
		var c: int = q2[qi]
		qi += 1
		var nd: int = d[c] + 1
		var b := c * 8
		for k in 8:
			var ai: int = nb[b + k]
			if ai < 0 or d[ai] <= nd:
				continue
			d[ai] = nd
			q2[qn] = ai
			qn += 1
	return d


var _nb := PackedInt32Array()
var _nb_src := PackedByteArray()


## Each open cell's open neighbours (8 slots, -1 for none), with the rule the
## flood always had: no cutting a corner between two walls.
func _build_nb() -> void:
	_nb.resize(NCELL * 8)
	_nb.fill(-1)
	for cy in GH:
		for cx in GW:
			var c := _idx(cx, cy)
			if blocked[c] == 1:
				continue
			var k := 0
			for oy in range(-1, 2):
				for ox in range(-1, 2):
					if ox == 0 and oy == 0:
						continue
					var ax := cx + ox
					var ay := cy + oy
					if ax < 0 or ay < 0 or ax >= GW or ay >= GH:
						continue
					var ai := _idx(ax, ay)
					if blocked[ai] == 1:
						continue
					if ox != 0 and oy != 0:
						if blocked[_idx(ax, cy)] == 1 or blocked[_idx(cx, ay)] == 1:
							continue
					_nb[c * 8 + k] = ai
					k += 1
	_nb_src = blocked.duplicate()


# ------------------------------------------------------------------- match --

func _new_game() -> void:
	_make_map()
	px = PackedFloat32Array(); py = PackedFloat32Array()
	vx = PackedFloat32Array(); vy = PackedFloat32Array()
	dirx = PackedFloat32Array(); diry = PackedFloat32Array()
	hp = PackedFloat32Array(); team = PackedByteArray()
	for t in range(2):
		var c := _spawn_centre(t)
		for _i in range(ARMY):
			var p := c
			for _tries in range(30):
				p = c + Vector2(rng.randf_range(-3.5, 3.5), rng.randf_range(-3.5, 3.5))
				if _open(int(p.x), int(p.y)):
					break
			px.push_back(p.x); py.push_back(p.y)
			vx.push_back(0.0); vy.push_back(0.0)
			dirx.push_back(0.0); diry.push_back(0.0)
			hp.push_back(MAXHP); team.push_back(t)
	head = PackedInt32Array(); head.resize(NCELL)
	cnt0 = PackedInt32Array(); cnt0.resize(NCELL)
	cnt1 = PackedInt32Array(); cnt1.resize(NCELL)
	nxt = PackedInt32Array(); nxt.resize(px.size())
	cursor = [_spawn_centre(0), _spawn_centre(1)]
	fcell = [-1, -1]
	ai_goal = _spawn_centre(1)
	ai_t = 0.0
	pop = [ARMY, ARMY]
	over = false
	winner = -1
	clock = 0.0
	queue_redraw()


func _save() -> void:
	if machine:
		machine.sh_on(0, 'echo "%d %d" > ~/.liquid' % [wins[0], wins[1]])


func _process(dt: float) -> void:
	if over:
		return
	# Drone Adventure: the cursors move every frame, the armies at SIM_HZ
	# (the original ran everything every frame). Speeds are per second, so
	# the match plays the same, at about half the cost.
	_move_cursors(min(dt, 0.05))
	_sim_acc += min(dt, 0.1)
	if _sim_acc < 1.0 / SIM_HZ:
		queue_redraw()
		return
	var h: float = 1.0 / SIM_HZ
	_sim_acc = minf(_sim_acc - h, h)
	clock += h
	frame += 1
	_refresh_fields()
	_rebuild_buckets()
	_step(h)
	_count()
	# Two armies that both chase the other's centre of mass grind against each
	# other and trade fighters one for one: a test match sat at 304 against 296
	# after a full two and a half minutes. So, as in the original, the clock is
	# part of the win condition -- wipe them out, or be ahead when it runs out.
	if pop[0] == 0 or pop[1] == 0 or clock >= LIMIT:
		over = true
		if pop[0] == pop[1]:
			winner = -1
		else:
			winner = 0 if pop[0] > pop[1] else 1
		if winner >= 0:
			wins[winner] += 1
			_save()
	queue_redraw()


func _rebuild_buckets() -> void:
	head.fill(-1)
	cnt0.fill(0)
	cnt1.fill(0)
	for i in range(px.size()):
		var cx := int(px[i])
		var cy := int(py[i])
		if cx < 0: cx = 0
		elif cx >= GW: cx = GW - 1
		if cy < 0: cy = 0
		elif cy >= GH: cy = GH - 1
		var c := cy * GW + cx
		nxt[i] = head[c]
		head[c] = i
		if team[i] == 0:
			cnt0[c] += 1
		else:
			cnt1[c] += 1


func _refresh_fields() -> void:
	# Only re-flood when a cursor has actually crossed into another cell.
	# Otherwise this would be two floods a frame for no change in the answer.
	#
	# Drone Adventure: and at most ONE flood a tick, the sides taking turns,
	# so two cursors crossing cells together never cost two floods in one
	# frame (each is a few milliseconds of GDScript on a Steam Deck).
	var c0 := _cell_of(cursor[0])
	var c1 := _cell_of(cursor[1])
	var want0: bool = c0 != fcell[0]
	var want1: bool = c1 != fcell[1]
	if field0.size() != NCELL or field1.size() != NCELL:
		# A new match: both sides need a field before anybody moves.
		field0 = _flood(c0)
		field1 = _flood(c1)
		fcell[0] = c0
		fcell[1] = c1
		return
	if want0 and (not want1 or _flood_turn == 0):
		field0 = _flood(c0)
		fcell[0] = c0
		_flood_turn = 1
	elif want1:
		field1 = _flood(c1)
		fcell[1] = c1
		_flood_turn = 0


# One tick of the fluid. Every fighter: look up its next step from its side's
# distance field, shove off whoever it is standing on, hurt whoever is hostile
# and close, then move with walls stopping one axis at a time so it slides
# along a face instead of sticking to it.
func _step(dt: float) -> void:
	var n := px.size()
	var wall := blocked                    # locals: member lookups are not free
	var cur0: Vector2 = cursor[0]
	var cur1: Vector2 = cursor[1]
	var blend: float = min(1.0, ACCEL * dt)
	var vmax := SPEED * 1.8
	var phase := frame % FLOW_EVERY
	for i in range(n):
		var t: int = team[i]
		var x: float = px[i]
		var y: float = py[i]
		var cx := int(x)
		var cy := int(y)
		if cx < 0: cx = 0
		elif cx >= GW: cx = GW - 1
		if cy < 0: cy = 0
		elif cy >= GH: cy = GH - 1
		var row := cy * GW

		if i % FLOW_EVERY == phase:
			var f: PackedInt32Array = field0 if t == 0 else field1
			var cur: Vector2 = cur0 if t == 0 else cur1
			# Aim of the tie-break: in open ground several neighbours are the
			# same distance from the cursor, so preferring the one that lines up
			# with the straight run to the cursor keeps the flow from crabbing
			# diagonally in staircases when it could just walk over.
			var wx := cur.x - x
			var wy := cur.y - y
			var wl := sqrt(wx * wx + wy * wy)
			if wl > 0.001:
				wx /= wl
				wy /= wl
			var bestscore := 1.0e18
			var bx2 := 0.0
			var by2 := 0.0
			for k in range(8):
				var ax: int = cx + OX[k]
				var ay: int = cy + OY[k]
				if ax < 0 or ay < 0 or ax >= GW or ay >= GH:
					continue
				var arow := ay * GW
				if wall[arow + ax] == 1:
					continue
				if OX[k] != 0 and OY[k] != 0:
					if wall[arow + cx] == 1 or wall[row + ax] == 1:
						continue      # no squeezing through a corner join
				var dv: int = f[arow + ax]
				if dv >= FAR:
					continue
				var sc: float = float(dv) - 0.4 * (ONX[k] * wx + ONY[k] * wy)
				if sc < bestscore:
					bestscore = sc
					bx2 = ONX[k]
					by2 = ONY[k]
			if f[row + cx] == 0:
				# Standing on the cursor: mill about it rather than pile up.
				bx2 = wx * 0.35
				by2 = wy * 0.35
			dirx[i] = bx2
			diry[i] = by2

		# One pass over the nine surrounding buckets does both jobs: the shove
		# that keeps the blob liquid, and the fighting.
		var pushx := 0.0
		var pushy := 0.0
		if i % NEIGH_EVERY == frame % NEIGH_EVERY:
			var ndt := dt * NEIGH_EVERY      # this pass stands in for the skipped one
			var foe: PackedInt32Array = cnt1 if t == 0 else cnt0
			# Enemies within reach, read off the counts. A fighter's reach is
			# about one cell, so its own cell counts fully and the ring around
			# it counts for the fraction of it that is actually in range.
			var press := float(foe[row + cx])
			for k in range(8):
				var ax: int = cx + OX[k]
				var ay: int = cy + OY[k]
				if ax < 0 or ay < 0 or ax >= GW or ay >= GH:
					continue
				press += float(foe[ay * GW + ax]) * (0.2 if (OX[k] != 0 and OY[k] != 0) else 0.35)
			if press > 0.0:
				# Capped at three attackers so a fighter surrounded by a crowd
				# dies fast but not instantly; uncapped, a front line evaporates
				# the moment it touches and the battle has no shove to it.
				hp[i] -= DPS * ndt * min(press, 3.0)
				if hp[i] <= 0.0:
					# Converted, not killed. The loser's fighter joins the
					# winner weak, which is what makes a won engagement
					# snowball.
					team[i] = 1 - t
					hp[i] = REVIVE
					vx[i] = 0.0
					vy[i] = 0.0
					continue
			else:
				hp[i] = min(MAXHP, hp[i] + HEAL * ndt)

			# Shoving, sampled: a few neighbours per bucket is enough of a nudge.
			for oy2 in range(-1, 2):
				var by := cy + oy2
				if by < 0 or by >= GH:
					continue
				var brow := by * GW
				for ox2 in range(-1, 2):
					var bx := cx + ox2
					if bx < 0 or bx >= GW:
						continue
					var j: int = head[brow + bx]
					var seen := 0
					while j != -1 and seen < NEIGH_CAP:
						if j != i:
							seen += 1
							var ddx: float = px[j] - x
							var ddy: float = py[j] - y
							var d2 := ddx * ddx + ddy * ddy
							if d2 < SEP_R2 and d2 > 0.000001:
								var dl := sqrt(d2)
								var sf: float = (SEP_R - dl) / dl
								pushx -= ddx * sf
								pushy -= ddy * sf
						j = nxt[j]

		var nvx: float = vx[i] + (dirx[i] * SPEED - vx[i]) * blend + pushx * SEP_K * dt
		var nvy: float = vy[i] + (diry[i] * SPEED - vy[i]) * blend + pushy * SEP_K * dt
		var sp := sqrt(nvx * nvx + nvy * nvy)
		if sp > vmax:
			nvx = nvx / sp * vmax
			nvy = nvy / sp * vmax
		var tx := x + nvx * dt
		var ty := y + nvy * dt
		# Axis-by-axis wall test: blocked diagonally, a fighter keeps the
		# component that is still legal and slides along the face.
		var ix := int(tx)
		var iy := int(ty)
		if ix < 0 or ix >= GW or wall[row + ix] == 1:
			tx = x
			ix = cx
			nvx *= -0.2
		if iy < 0 or iy >= GH or wall[iy * GW + ix] == 1:
			ty = y
			nvy *= -0.2
		px[i] = clamp(tx, 0.6, GW - 0.6)
		py[i] = clamp(ty, 0.6, GH - 0.6)
		vx[i] = nvx
		vy[i] = nvy


func _count() -> void:
	var a := 0
	for i in range(team.size()):
		if team[i] == 0:
			a += 1
	pop = [a, team.size() - a]


# ------------------------------------------------------------------ player --

func _move_cursors(dt: float) -> void:
	# WASD nudges the cursor for anyone who would rather not hold the mouse in
	# the window; the mouse sets it outright in _gui_input.
	var d := Vector2.ZERO
	if held.get(KEY_W, false) or held.get(KEY_UP, false):
		d.y -= 1.0
	if held.get(KEY_S, false) or held.get(KEY_DOWN, false):
		d.y += 1.0
	if held.get(KEY_A, false) or held.get(KEY_LEFT, false):
		d.x -= 1.0
	if held.get(KEY_D, false) or held.get(KEY_RIGHT, false):
		d.x += 1.0
	if d != Vector2.ZERO:
		cursor[0] = _clamp_cursor(cursor[0] + d.normalized() * 22.0 * dt)
	_ai_cursor(dt)


func _clamp_cursor(p: Vector2) -> Vector2:
	return Vector2(clamp(p.x, 0.5, GW - 0.5), clamp(p.y, 0.5, GH - 0.5))


# The computer plays the only two moves this game really has: go where the
# enemy is thin, and get out of where you are being beaten.
#
# It scores the map in coarse blocks rather than cells, because a cursor that
# reacts to individual fighters twitches, and a twitching cursor tears its own
# army into ribbons. It re-decides twice a second and then walks the cursor
# there at a limited speed, so its blob arrives as a blob.
const BW := 8
const BH := 5


func _ai_cursor(dt: float) -> void:
	ai_t -= dt
	if ai_t <= 0.0:
		ai_t = 0.5
		var mine := []
		var theirs := []
		mine.resize(BW * BH); theirs.resize(BW * BH)
		mine.fill(0.0); theirs.fill(0.0)
		for i in range(px.size()):
			var bx := int(clamp(px[i] / GW * BW, 0, BW - 1))
			var by := int(clamp(py[i] / GH * BH, 0, BH - 1))
			var w: float = hp[i] / MAXHP        # a hurt fighter is worth less
			if team[i] == 1:
				mine[by * BW + bx] += w
			else:
				theirs[by * BW + bx] += w
		# Attack unless the whole army is losing. An earlier version required
		# local superiority before it would move on a block, which sounds
		# prudent and is in fact a deadlock: at the start it has nobody near the
		# enemy, so no block ever qualifies, and it sat in its corner for the
		# full 150 seconds of a test match without a single fighter changing
		# sides. You have to walk over there to be strong over there.
		var attack: bool = float(pop[1]) >= 0.85 * float(pop[0])
		var best := -1.0e18
		var goal := ai_goal
		var rally := Vector2.ZERO
		var rw := 0.0
		for by2 in range(BH):
			for bx2 in range(BW):
				# Strength "nearby" is the block plus its neighbours: the fight
				# in one block is decided by who can walk into it.
				var m := 0.0
				var e := 0.0
				for oy in range(-1, 2):
					for ox in range(-1, 2):
						var xx := bx2 + ox
						var yy := by2 + oy
						if xx < 0 or yy < 0 or xx >= BW or yy >= BH:
							continue
						m += mine[yy * BW + xx]
						e += theirs[yy * BW + xx]
				var c := Vector2((bx2 + 0.5) / BW * GW, (by2 + 0.5) / BH * GH)
				if m > rw:
					rw = m
					rally = c
				# The candidate has to have enemies standing in it, not merely
				# next to it. Scoring on the neighbourhood alone picked the
				# empty block beside their blob -- the thinnest place near the
				# enemy is the place the enemy is not -- and the computer then
				# parked eight cells short of contact and stood there for the
				# rest of the match.
				if theirs[by2 * BW + bx2] <= 0.0 or not attack:
					continue
				# Of the places the enemy is, go for the thin one, and prefer
				# the ones near enough that the army arrives as an army. The
				# minus sign on e is the whole tactic: a weak cluster is a meal,
				# a strong one is a wall.
				var sc := m - 1.2 * e - c.distance_to(cursor[1]) * 0.15
				if sc > best:
					best = sc
					goal = c
		if best <= -1.0e17:
			# Losing overall, or the enemy is nowhere it can see: fall back on
			# its own largest mass. That pulls the stragglers home into one blob
			# instead of feeding them to the front a few at a time, and fighters
			# with nobody hostile beside them heal.
			goal = rally if rw > 0.0 else cursor[1]
		ai_goal = goal

	var to: Vector2 = ai_goal - cursor[1]
	var step := 20.0 * dt
	if to.length() <= step:
		cursor[1] = _clamp_cursor(ai_goal)
	else:
		cursor[1] = _clamp_cursor(cursor[1] + to.normalized() * step)


func _gui_input(e: InputEvent) -> void:
	if e is InputEventMouseButton and e.pressed:
		grab_focus()
		accept_event()
		return
	if e is InputEventMouseMotion:
		var g := _to_grid((e as InputEventMouseMotion).position)
		if g.x > -900.0:
			cursor[0] = _clamp_cursor(g)
		return
	if not (e is InputEventKey):
		return
	var k := e as InputEventKey
	if k.pressed and k.keycode == KEY_R:
		accept_event()
		_new_game()
		return
	match k.keycode:
		KEY_W, KEY_A, KEY_S, KEY_D, KEY_UP, KEY_DOWN, KEY_LEFT, KEY_RIGHT:
			held[k.keycode] = k.pressed
			accept_event()


# ------------------------------------------------------------------ render --

func _cell_px() -> float:
	return min(size.x / float(GW), (size.y - TOP - FOOT) / float(GH))


func _origin() -> Vector2:
	var c := _cell_px()
	return Vector2((size.x - GW * c) * 0.5, TOP + (size.y - TOP - FOOT - GH * c) * 0.5)


func _to_grid(p: Vector2) -> Vector2:
	var c := _cell_px()
	if c <= 0.0:
		return Vector2(-999, -999)
	var o := _origin()
	return Vector2((p.x - o.x) / c, (p.y - o.y) / c)


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), BG)
	var c := _cell_px()
	if c < 1.0:
		draw_string(mono, Vector2(6, 20), "too small", HORIZONTAL_ALIGNMENT_LEFT, -1, 11, FAINT)
		return
	var o := _origin()
	draw_rect(Rect2(o, Vector2(GW * c, GH * c)), Color("#e7e3d8"))

	# Walls. Runs of blocked cells are merged along each row so a solid block is
	# a handful of rectangles rather than one per cell.
	for y in range(GH):
		var x := 0
		while x < GW:
			if blocked[_idx(x, y)] == 0:
				x += 1
				continue
			var x2 := x
			while x2 < GW and blocked[_idx(x2, y)] == 1:
				x2 += 1
			draw_rect(Rect2(o + Vector2(x * c, y * c), Vector2((x2 - x) * c, c)), WALL)
			if y == 0 or blocked[_idx(x, y - 1)] == 0:
				draw_line(o + Vector2(x * c, y * c + 1.0),
					o + Vector2(x2 * c, y * c + 1.0), WALL_TOP, 1.0)
			x = x2

	var r: float = max(1.0, c * 0.62)
	var half := r * 0.5
	for i in range(px.size()):
		var f: float = clamp(hp[i] / MAXHP, 0.0, 1.0)
		var col: Color = C1_PALE.lerp(C1, f) if team[i] == 0 else C2_PALE.lerp(C2, f)
		draw_rect(Rect2(o.x + px[i] * c - half, o.y + py[i] * c - half, r, r), col)

	for t in range(2):
		var p: Vector2 = o + cursor[t] * c
		var col2: Color = C1 if t == 0 else C2
		draw_circle(p, max(3.0, c * 1.1), Color(col2.r, col2.g, col2.b, 0.22))
		draw_line(p + Vector2(-c, 0), p + Vector2(c, 0), col2, 1.5)
		draw_line(p + Vector2(0, -c), p + Vector2(0, c), col2, 1.5)

	_draw_hud()


func _draw_hud() -> void:
	draw_rect(Rect2(0, 0, size.x, TOP), Color(1, 1, 1, 0.8))
	draw_string(mono, Vector2(8, 15), "gliquid", HORIZONTAL_ALIGNMENT_LEFT, -1, 14, INK)
	var hint := "R restarts"
	if size.x >= 560.0:
		hint = "mouse or wasd moves your cursor -- the army follows.   R restarts"
	draw_string(mono, Vector2(8, 29), hint, HORIZONTAL_ALIGNMENT_LEFT, -1, 10, FAINT)

	# One bar, split where the two populations meet: the score and the shape of
	# the match in the same object.
	var bw: float = min(240.0, max(80.0, size.x * 0.34))
	var bx: float = size.x - bw - 8.0
	var total: float = float(max(1, pop[0] + pop[1]))
	draw_rect(Rect2(bx, 6, bw, 12), C2)
	draw_rect(Rect2(bx, 6, bw * float(pop[0]) / total, 12), C1)
	draw_rect(Rect2(bx, 6, bw, 12), Color(0, 0, 0, 0.25), false, 1.0)
	draw_string(mono, Vector2(bx, 30), "you %d" % pop[0],
		HORIZONTAL_ALIGNMENT_LEFT, bw, 10, C1)
	draw_string(mono, Vector2(bx, 30), "%d computer" % pop[1],
		HORIZONTAL_ALIGNMENT_RIGHT, bw, 10, C2)

	var left: int = int(max(0.0, LIMIT - clock))
	draw_string(mono, Vector2(0, 15), "%d:%02d" % [left / 60, left % 60],
		HORIZONTAL_ALIGNMENT_CENTER, size.x, 12, INK if left > 20 else C2)

	if over:
		var t := "a draw"
		if winner == 0:
			t = "you win"
		elif winner == 1:
			t = "the computer wins"
		draw_rect(Rect2(0, size.y / 2 - 30, size.x, 60), Color(0.98, 0.97, 0.94, 0.9))
		draw_string(mono, Vector2(0, size.y / 2 + 2), t + " -- R for another",
			HORIZONTAL_ALIGNMENT_CENTER, size.x, 15, INK)
		draw_string(mono, Vector2(0, size.y / 2 + 22),
			"match %d - %d, kept in ~/.liquid" % [wins[0], wins[1]],
			HORIZONTAL_ALIGNMENT_CENTER, size.x, 10, FAINT)

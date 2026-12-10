# Dogfight RL: a learned whoop pilot ("The Net")

A small neural network that learned to fly and fight in the dogfight gym by
reinforcement learning with self-play, and the tools that made it. The game
side is `features/dogfight/net_pilot.gd` plus the weights in
`features/dogfight/nets/`. Nothing here runs in the game; everything is local.

## What is where

| File | What it does |
|---|---|
| `godot/export_arena.gd` | Runs the game headless and dumps the stock whoop's flight / gun constants (read off `drone.tscn`), the arena rules and every collision box of the gym to `data/arena.json`. |
| `godot/export_traj.gd` | Flies the real airframe (Jolt + `flight_model.gd`) through a scripted stick sequence and logs its state every tick. |
| `consts.py`, `flight.py` | `flight_model.gd` ported line by line to batched PyTorch, plus the rigid-body step Jolt does to a free body. |
| `validate_flight.py` | Replays the game's stick log through `flight.py` and reports the drift. |
| `env.py` | The fast simulator: thousands of 1v1 duels on the GPU, each in its own arena under its own rules (flight, box collisions, pellets, line of sight, the range fan, routes, observations, rewards). `OBS_LAYOUT` in this file is the observation specification (the general layout, 168 inputs). |
| `navfield.py` | The earlier single-venue route table. Not used any more (routes are per layout in `env.py` `Bank`); kept for the commits that train the older layouts. |
| `procgen.py` | Procedural arenas (rooms, houses, mazes, halls, outdoor) with pads, pickup spots and route grids; also turns a real venue's export into the same form. |
| `bots.py` | Six simple scripted sim pilots (passive, turret, strafer, chaser, peeker, camper). Not ports of `whoop.gd`. |
| `train.py` | PPO (our own compact implementation) with a curriculum and a league of frozen past versions. |
| `evaluate.py` | In the simulator: a checkpoint against every scripted style and league member. |
| `export_weights.py` | Checkpoint -> the JSON file `net_pilot.gd` loads. |
| `godot/duel.gd`, `run_duel.sh` | Headless duels in the real arena: The Net against club pilots' sheets or another network; results, soak flags, tracks, parity dumps. |
| `godot/ladder.gd`, `run_ladder.sh`, `ladder_table.py` | The whole ladder headless with a test pilot in the seat: difficulty curve and soak of every format. |
| `parity.py` | Rebuilds The Net's observations from raw game state with `env.py` and compares them (and the network's outputs) with what `net_pilot.gd` computed in the game. Takes the venue as its third argument. |
| `eval_table.py` | Results tables from `duel.gd`'s OUT files: knockout wins apart from clock results, round lengths, accuracy, time in sight, pickups, heat, knocks, stuck flags, how much the fallback navigator flew, decision cost. |
| `plots.py`, `summarise.py` | Learning curves, top-down tracks of real matches (`tracks_venue` for any venue), and the older results table from `duel.gd`'s OUT files. |

## Reproduce

```bash
cd /path/to/drone-adventure
python3 -m venv ~/.venvs/dogfight_rl && ~/.venvs/dogfight_rl/bin/pip install torch numpy matplotlib
PY=~/.venvs/dogfight_rl/bin/python; RL=$PWD/tools/dogfight_rl; S=/some/scratch/dir; mkdir -p $S/xdg

# 1. Constants and geometry out of the game (again whenever the gym or the flight tuning changes).
OUT=$RL/data/arena.json XDG_DATA_HOME=$S/xdg ./godot.linuxbsd.editor.x86_64 --headless --script $RL/godot/export_arena.gd

# 2. Validate free flight against the real airframe.
OUT=$S/traj.json XDG_DATA_HOME=$S/xdg ./godot.linuxbsd.editor.x86_64 --headless --fixed-fps 60 --script $RL/godot/export_traj.gd
(cd $RL && $PY validate_flight.py $S/traj.json)

# 3. Train (checkpoints and logs go to the scratch directory; --resume continues one).
#    (History: these were the settings of the gym's first network, with the simulator of that commit. Today's
#    train.py trains the general pilot: see "The general pilot" below. `--banks gym:16384 --home_rules 1` is gym only.)
#    The defaults alone (no clock penalty, no floor cost) reproduce the floor-camping pilot described below.
(cd $RL && $PY train.py --out $S/run1 --hours 1.1 --iters 800 --clock_reward 0.25 --clock_penalty 1.0 \
   --ground_cost 0.02 --slide_knock 3 --shot_cost 0.008 --shot_cost_end 0.016 --shot_ramp 800 --blind_cost 0.01 \
   --idle_cost 0.003 --time_cost 0.0005 --hit_bonus 0.05 --ent 0.006 --hidden_spawn 0.25)

# 4. Export the weights the game loads.
(cd $RL && $PY export_weights.py $S/run1/latest.pt ../../features/dogfight/nets/the_net.json)

# 5. Evaluate: in the simulator, then in the real game (headless), then parity and figures.
(cd $RL && $PY evaluate.py $S/run1/latest.pt --deterministic)
SCRATCH=$S FOES=wobbles,slowroll,tater,tot,whistle,noodle,skeeter,pixel,fridge,knitpick,blackout N=20 \
  OUT=$S/duels.json PARITY=$S/parity.json TRAJ=1 $RL/run_duel.sh duels 3000
(cd $RL && $PY parity.py $S/parity.json ../../features/dogfight/nets/the_net.json)
(cd $RL && $PY plots.py curves $S/run1/log.jsonl $S/curves.png && $PY plots.py tracks $S/duels.json $S/tracks.png)
```

`run_duel.sh` uses a throw-away `XDG_DATA_HOME` under `$SCRATCH`; no save or
settings file of the player's is read or written.

## The general pilot (one net for any space and any gun)

`features/dogfight/nets/general_net.json`, board "Net version: General" (the default in The Glow Pit and in
any venue without a specialist; selectable in the gym and the manor). Everything below replaces the
venue-specific simulator of the earlier runs: `env.py` now trains this layout only (the 72 / 96 / 116 / 148
layouts are in the commits before; their nets still load and fly in the game).

**Inputs: 168, all relative** (`OBS_LAYOUT` in `env.py`; `net_pilot.gd` `_observe_general()`): no position,
heading, height or venue search points. Own motion and gun state; the opponent (or its last sighting) in the
heading and gun frames; a *firing solution* (where the gun must point for this round's speed and drop, with
lead); 42 range rays to 40 m, log scaled; *hearing* (the opponent's true position plus a wandering error of
0.5 m + 8 % of the distance, to 50 m, with a valid flag); the two nearest pickups; three *route hints*
(opponent, two pickups: direction of the route's next point, route length, valid flag); 14 *rule inputs*
(round speed, gravity, range, damage over hit points, fire interval, heat limit / cooling / delay / resume,
shield, repair, respawn). Network 168-160-160-6, 53,766 parameters.

**Per-duel arenas and rules** (`env.py` `Geometry` / `Bank`): duels are laid out bank after bank, layout after
layout; a bank is a stack of layouts padded to one size (boxes, route grid, all-pairs route table), so rays,
collisions and routes are batched without gathering boxes per ray. `--banks proc:256:48,gym:2048,mansion:2048`
is 256 procedural layouts with 48 duels each plus the two real exports. Every duel draws its rules at the
start of a round (`_draw_rules`): its venue's own row (60 % of the rounds in a real venue), the gym's or the
manor's row anywhere, or random rules reaching past all three rows (damage 4..34, round speed 25..115 m/s,
gravity 0 or 1.5..12, heat or none, fire rate 0.6..1.6 x, ...). The Glow Pit's geometry and its exact rule row
are never trained on: it is the zero-shot test.

**Procedural arenas** (`procgen.py`, `python procgen.py 1 /scratch/layouts.png` draws a sheet): rooms from a
closet to a hangar with clutter, houses (rooms, doors with lintels, one to four storeys joined by shafts,
stair wells and atria), mazes of partial-height walls, open halls with pillars, blocks and mezzanines,
outdoor (ground, buildings, trees, the lid out of ray range). Each gets four pads, 0..16 pickup spots and a
route grid like nav.gd's (cell 1..6 m, at most 768 cells); everything is built on that grid so doors and
floor openings sit on cell centres. `--regen_every 10 --regen_n 32` replaces 32 of the 256 every 10 iterations.

**Dropout**: 20 % of pilots are deaf for the round (`--hear`), 30 % get no route hints (`--hints`: the open
world has no route graph), and the hint to the opponent appears 0.1..1.2 s after sight is lost (in the game
it waits for a distance field).

**Reward**: as before (damage, knockout, clock = loss for both, hit bonus, per-shot cost with blind extra,
in-view-not-firing cost, resting / scraping cost), plus two for big spaces: `--seek` per metre closer along
the route while out of sight (and the same taken back per metre further), and `--lurk_cost` per decision
spent out of sight for over 3 s while nearly standing still.

**In the game** (`net_pilot.gd`): route hints never call A*. `routes_for()` flattens the venue's route graph
once (kept on the arena node); `_field_job()` works out the route length from every cell to one goal cell on
a worker thread, cached per goal cell; `_hint()` is a table look-up and 18 additions, and averages all next
points within 5 cm of the best (a grid is full of ties; the simulator does the same, which is what brought
the hint parity error from 0.13 to under 0.02). A moving goal asks for a new field at most every 0.4 s and
the last one serves meanwhile.

**The fallback navigator** (`net_pilot.gd` `_assist()`; every net, every venue; not learned): when the
opponent has been out of sight for 6 s without the net getting 2 m closer, a hand-written route follower
takes the sticks, flies to the last sighting and then to the opponent's true position, and hands back when
the opponent is in sight. `nav_assist = false` (duel.gd `KNOBS=nav_assist=0`) switches it off; duel.gd
`FOES=hider` is a test opponent that flies to the far end of the venue and sits there.

**TRIPLE SHOT** is counted in trigger pulls (20), in the game (`fighter.gd` `gun_fired()`) and here.

**Training with the navigator and with the Original** (`train.py`): the same fallback is in the rollout
(`--nav_assist 1`, a scripted route follower from `bots.py` that knows where the opponent is): steps it
flies are not the pilot's and are left out of the update. Without it two copies of the net wait for each
other in the simulated manor (half of those rounds ran out of time, and the net never learned to follow the
route hints across storeys); with it 1-2 % do. `--legacy the_net.json` seats the gym's Original as a frozen
opponent in 35 % of the gym bank's rounds through its own 72-input layout (`env.legacy_obs()`); the league's
scripted share has more passive and camping pilots than the gym runs had (`STAGES`).

```bash
# the general run (as launched; --resume continues; one trainer per --out directory)
$PY train.py --out $S/g1 --hours 6 --exploiters 0 --seek 0.02 --lurk_cost 0.004 --legacy ../../features/dogfight/nets/the_net.json
$PY export_weights.py $S/g1/latest.pt ../../features/dogfight/nets/general_net.json --name GENERAL
# parity in each venue (random pads, pickups on)
SCRATCH=$S VENUE=neon NET=$S/g.json FOES=noodle N=1 PICKUPS=1 PARITY=$S/par.json ./run_duel.sh par && $PY parity.py $S/par.json $S/g.json neon
# real-game tables: classic pilots, test sheets, the hider; head to head against a specialist
SCRATCH=$S VENUE=mansion NET=$S/g.json FOES=camper N=4 PICKUPS=1 TRAJ=1 OUT=$S/m_camper.json ./run_duel.sh m_camper
SCRATCH=$S VENUE=mansion NET=$S/g.json OLDNET=res://features/dogfight/nets/manor_net.json FOES=oldnet N=10 PICKUPS=1 OUT=$S/h2h.json ./run_duel.sh h2h
$PY eval_table.py camper=$S/m_camper.json h2h=$S/h2h.json
$PY plots.py tracks_venue $S/m_camper.json $S/tracks.png mansion
# in the simulator, anywhere, under any rule row
$PY evaluate.py $S/g1/latest.pt --banks neon:2048 --rules neon --deterministic
```

### What the general run found (December 2026)

Validation of the rebuilt simulator: free flight against the real airframe unchanged (open loop, 40 s: 4 mm);
observation parity in all three venues to 5e-7 on everything but the route hints, 0 line-of-sight
disagreements, 0 of 156,576 rays off by more than 0.02; pickup hints mean error 0.0005-0.003, opponent hint
0.007-0.011 (the decisions on which the game still flies the previous distance field); a gym-only retrain
(18 minutes, 200 iterations) won 18 of 18 against classic pilots in the real gym.

The runs (RTX 3090, 16,384 duels, 5.5-6 s an iteration; about 6.5 GPU hours in all):

1. **g1/g2, 3.5 h, a league from scratch.** Flyable everywhere after 27 minutes (250 iterations: 18 of 18
   knockout wins against classic pilots in the three venues, the Glow Pit zero-shot at 29-42 % accuracy where
   the gym nets manage 2-14 %). It then plateaued: iterations 1350 and 1750 were indistinguishable in the
   real game (level with manor_net, 1 win in 20 against the gym's Original).
2. **The exploitability check on it** (`--versus`, 36 minutes, a fresh pilot): beat it in the real game in every
   venue (gym 6 of 8, manor 5 of 8, Glow Pit 7 of 8). As in the gym runs, a fresh specialist against the
   frozen best is the best trainer here.
3. **g3, 2.4 h, a league seeded from that pilot** (the step-1 net a permanent league member, the Original in
   the gym bank): the shipped `general_net.json` (iteration 1700 of it).
   Another 200 iterations (to 1897) changed nothing against the specialists (manor_net 12:0, Original 10:2,
   Mk II 4:8) and split against iteration 1700 itself (gym 9:5, manor 6:8, Glow Pit 12:2), and the simulator's
   win rate against the Original had sat at 0.57-0.58 for 200 iterations: training was stopped there.

The shipped net in the real game (pickups on, random pads, fallback navigator on, as the game plays it):

| venue | vs classic pilots, expert, human, camper, hider (24 matches) | head to head, 12 matches | accuracy | median round | knocks a match |
|---|---|---|---|---|---|
| gym | 24 by knockouts, rounds 48:0 | Original 11:1 (rounds 23:8); Mk II 3:9 (7:19) | 31-39 % | 5 s | 3-5 |
| Creaky Manor | 24 by knockouts, rounds 72:0 | manor_net 12:0 (36:10) | 52-59 % | 23-28 s | 14-26 |
| The Glow Pit (zero-shot) | 23 by knockouts, 1 clock lead, rounds 71:0 | the gym's Original 10:0, a clock tie and a clock loss (33:7) | 24-48 % | 10-16 s | 9-18 |

A decision costs 0.85-0.9 ms on the desktop measured alone (42 rays, the 168-160-160-6 network; a navigator
decision skips the network), with none over 3 ms in 7,000 decisions; with seven Godot processes in parallel
about 1 % go over 3 ms, for the specialists' older layouts as well.

What to know:

* **Self-play does not teach going to find someone in a big building.** Two copies wait for each other: in
  the simulated manor half of the self-play rounds ran out of time whatever the approach reward (0.004 or
  0.02 a metre) or the cost for lurking, and the net never learned to follow the route hints between storeys
  (41 % wins against a passive target there, the rest on the clock). The fallback navigator in the game, and
  the same thing in the training rollouts, is what fixed that; the net itself still does not search.
* **The firing-solution input is what carries over to other guns**: no retraining for the paintballs.
* **Hearing** is a real advantage over the classic pilots (they only know the last sighting). It is an input
  with a switch (`net_pilot.gd` `hearing`) and the net was trained with a fifth of its rounds deaf.
* **The navigator off** (`KNOBS=nav_assist=0`): against the camper sheet and the hider in the manor, 0 of 12
  matches were won by knockouts by either manor_net or the general net (stuck flags 34-77 per 3 matches); on,
  23 of 24 in the final matrix.
* Not measured: the ladder's handicap curve with this net, formats with more than two pilots, an
  exploitability check on the shipped file itself (every generation so far fell to a fresh specialist).

### For the open world later

The inputs were designed for it: rays, relative vectors, rules. What it would still take: (1) a host other
than `arena.gd` for `net_pilot.gd` (it reads `arena.ray / sight / rules / pickups / nav / time_left /
fighters`): a small interface object with those calls over the voxel world; (2) rays against voxel terrain
(42 physics rays a decision is the main cost; fewer pilots deciding per frame, or a cheaper terrain query);
(3) no route graph, so hints are flagged absent (trained for: 30 % of rounds) and the fallback navigator has
nothing to follow, so finding a target rests on hearing and sight; a coarse flight graph over the terrain
near the player would give both back; (4) rule rows for the other weapons (speed, drop, damage over hit
points, fire interval, heat) and a check that they fall inside the randomised ranges in `_draw_rules`;
(5) targets that are not whoops (size, hit points, speed) and several of them: the net was trained one
against one with a 0.67 m hit radius; (6) spaces larger than 130 m and open sky: the outdoor layouts are
walled at 60-130 m with a lid at 55 m, and hearing stops at 50 m; (7) a short fine-tune in a simulator
bank built from exported voxel chunks would be the safe way to do it rather than hoping for zero-shot.

## The pilot (the gym's first network; history from here on)

* **Network**: 72 -> 128 -> 128 -> 6, tanh; 26,630 parameters. The critic used in
  training (2 x 256, also sees the opponent's true state) is not exported.
* **Outputs**: forward, right, turn, up (in aim mode: gimbal up) in -1..1, the aim
  button, the trigger. `env.action_to_sticks()` / `net_pilot._sticks()` turn them
  into the four raw pad axes the flight model reads (`up` = 0 is the hover throttle).
* **Inputs**: see `OBS_LAYOUT` in `env.py`. Own motion and attitude, gun state,
  26 range rays (10 m) in the heading frame, the opponent's direction / distance /
  velocity / gun direction while in line of sight, otherwise where it was last seen
  and how long ago, the clock, own position and heading, the last action.
* **Reaction**: decides at 20 Hz (action held for 3 ticks) and sees the world
  100 ms late (`obs_delay` = 2 decisions). Both are fields of the weights file and
  arguments of `train.py`; a network must be trained with the values it is run with.
* **Smoothness**: a CAPS-style loss on the mean action between consecutive
  observations (`--smooth`) and a small cost on stick changes (`--jerk_cost`).

## Training

Reward: damage dealt minus taken (1.0 per 100 hit points), +1 / -1 for the
knockout, a clock term (see below), small costs for hard knocks, stick
changes and rounds fired, and the optional terms listed under "What the
first experiment found". Early shaping (gun near the
target while in sight, closing in while not) is on in stages 1 and 2 and
annealed to zero over the first 400 iterations of stage 3.

Curriculum (automatic): 1 shoot a passive target that starts close and in
sight -> 2 duel the scripted sim pilots -> 3 league: 25 % against itself,
37 % against frozen past versions (half uniformly, half weighted to the ones
it still loses to), 38 % scripted. A new version is frozen when the learner
wins over 60 % against the newest one (at least 40 iterations apart) or after
150 iterations.

There is no separate "learn to hover" stage: the game's angle mode levels the
craft and the `up` output is centred on the hover throttle, so a fresh network
already hovers.

## The second run (the league, memory, pickups)

`train.py` is now a small league in one process (one trainer per `--out` directory):

* **Main pilot** against itself, its frozen past versions, frozen exploiters, permanent members from
  earlier runs (`--extra_pool`: the floor camper and the first experiment's wall rusher) and the six
  scripted sim pilots.
* **Exploiters** (`--exploiters 2`): each plays only the current main pilot. Every `--expl_period`
  iterations one is frozen into the league (if it was winning at least 30 %) and restarted from the main
  pilot's weights.
* **Starts**: any two pads either way round, half of the pad launches facing a random way, half held on
  the pad for up to 1.2 s, half of all rounds starting airborne somewhere in the gym, a quarter of those
  out of sight with a stale last sighting. In the game `arena.shuffle_pads()` gives everyone a random pad
  each round whenever a net pilot is in the match.
* **Observation: 116 numbers** (see `OBS_LAYOUT` in `env.py`). On top of the first 66: the opponent's
  velocity when last seen, where the last hit came from and how long ago, whether the opponent is in aim
  mode / just fired, time since the launch, a search memory (seconds since each of 12 sectors of the gym was
  in plain view), two random numbers held for the round (so one network can open differently from round
  to round), the nearest live pickup and what it is, own and opponent's pickups in effect. No recurrent
  state: the "memory" is these hand-kept features, which keeps the GDScript forward pass a plain MLP.
* **Network**: 116 -> 160 -> 160 -> 6 (45,446 parameters). A checkpoint with fewer inputs resumes with the
  new inputs' weights at zero (it flies exactly as before until it learns to use them); older league
  members read their own prefix of the observation.
* **Pickups in the simulator**: the game's six nearest spots (four in two thirds of the rounds that have
  them), 15 s respawn, repair / rapid / triple / shield / turbo / mini modelled (triple as triple damage
  inside 6 m), seekers / bouncy / EMP present as "other" with no effect. Some rounds start with a whoop
  already holding one or already hurt. `--pickup_bonus` pays for taking one.
* **Contacts**: an 8.5 cm ball (was 7), whoops bump each other, `--bump_cost` 0.05 per m/s.
* `--versus ckpt` runs the exploitability check: a fresh pilot goes through stages 1 and 2, then plays
  only that frozen checkpoint.

```bash
# the second run, as launched (resumed a few times as features were added; see the report)
$PY train.py --out $S/v2 --hours 6 --extra_pool $S/final.pt,$S/run1/ckpt_000500.pt
# exploitability of a finished pilot
$PY train.py --out $S/expl --versus $S/v2/latest.pt --hours 0.5
# the ladder with net brains, a test pilot in the seat, every setting
SCRATCH=$S SEAT=human DIFF=1 N=3 OUT=$S/L_human_1.json ./run_ladder.sh L_human_1 && $PY ladder_table.py $S/L human
# head to head against other weights, random pads, pickups on
SCRATCH=$S NET=$S/new.json OLDNET=res://features/dogfight/nets/the_net.json FOES=oldnet PICKUPS=1 N=30 ./run_duel.sh h2h
```

In the game (`features/dogfight/net_pilot.gd`): every club pilot flies the net brain by default
(`arena.net_brains()`; "Brains: Classic" on the board restores the scripted pilots; the hoop and shuttle
matches always use the scripted brain). `KNOBS`, `H_BASE` and `H_SPAN` in `net_pilot.gd` set how much each
pilot is held back at each board setting; `set_handicap(h)` spreads one number over reaction delay, aim
noise, trigger lag. Changing the decision rate is not a usable handicap: it breaks the pilot outright.

## Venues (third round of work)

The arena now has three venues with their own rules (`arena_data.gd` `VENUES`): the gym (original rules),
Creaky Manor (`mansion`: 6 damage, gun heat, first to 3, 16 pickup spots) and The Glow Pit (`neon`:
arcing paintballs at 45 m/s, 10 damage). `godot/export_arena.gd` takes `VENUE=<id>` and writes
`data/arena_<id>.json` (the gym stays `data/arena.json`): collision boxes, pads, pickup spots, the venue's
rule row, the game's own route graph (nav.gd's AStar3D points and links) and the 16 search points.
`train.py --venue <id>` trains there; the runners take `VENUE=<id>`.

What the simulator now models, from the rule row: damage, heat (limit, cooling, delay, resume, rapid-fire
cooling), shield / repair / respawn numbers, the venue's pickup set (EMP stun included), any number of
pickup spots, ball speed, gravity and life (an arcing ball's wall hit is found by eight chords along its
flight; gravity first, then the move, as `pellets.gd`). `navfield.py` builds all-pairs route lengths on the
exported graph; the scripted sim pilots follow routes, the early shaping measures distance along them, and
the venue observation layout (148 inputs, `OBS_LAYOUT` in `env.py`) gives the pilot the direction of the
next route point towards the opponent's last known place and towards the two nearest pickups.
`net_pilot.gd` reads 72 / 96 / 116-input files (the gym's three nets, their own older layout) and 148-input
venue files. This simulator trains the 148 layout only; the gym nets' layout is in the commit before.

`features/dogfight/nets/manor_net.json`: 2.2 h league run in the manor (`m2`). Real game, classic pilots,
pickups on, 4 matches each against expert / human / camper / whistle / blackout / knitpick: 24 of 24,
rounds 60:0, 6 decided on the clock (the camper hides; it does not dig him out), accuracy 57 %, rounds a
median 38 s, 2.4 pickups a match, aim mode 19 % of the time, 13 knocks a match, 28 stuck flags (not
diagnosed). Known gaps: the route inputs do not match the simulator exactly (mean error 0.13 on the
direction components: the game refreshes routes every fourth decision and breaks ties differently); a
decision costs about 1.2 ms on a loaded machine (the A* queries); the handicap curve was never measured in
the manor; no specialist or exploiter cycle was run.

(The general pilot that came out of this is described at the top of this file's history section: see "The general pilot" above.)

### What the second run found

* A bug let the throttle's noise scale grow past its clamp (the entropy bonus pushed it for ever), so
  the first league run trained with maximum throttle noise and met frozen copies of itself that were far
  weaker in the simulator than in the game. Fixed (`logstd` is clamped after every step; league members
  fly at `--pool_temp` 0.3). Its best checkpoint still beat the first experiment's net 39 of 40.
* The exploitability check is the best trainer found so far. A fresh pilot trained for 0.6 h against that
  frozen checkpoint beat it 16 of 16 in the game; a league run seeded from that exploiter (1.2 h) beat the
  exploiter 29 of 30 and is the shipped `the_net_v2.json`. A second fresh exploiter, 0.6 h against the
  shipped one, beats it 18 of 20 by flying low and slow with aim mode 40 % of the time
  (`the_net_low.json`). So: nothing here is unexploitable, each generation is beaten by a specialist
  trained against it, and "fresh specialist, then league from it" repeated is the obvious next recipe.
* In-league exploiters restarted from the main pilot's weights never found much (5 to 15 % wins); fresh
  ones do. `--versus` runs are how to make league members worth having.
* Pickups: no checkpoint goes for them (0 to 0.3 a match); rounds are over in about ten seconds.
* Sampling the actions in the game (temperature 0.5 to 1) makes it weaker, not harder to read; the
  round-to-round variety comes from the random pads and the two "dice" inputs.

## What the first experiment found (December 2026)

* **Run A, the plain recipe** (damage, knockout, +-0.5 on the clock; nothing else): after 15 minutes it beat
  every club pilot in the real game; left to self-play for 45 minutes it drifted into sitting on the floor
  in aim mode with the trigger held, "winning" on the clock or on 0:0 ties. Strong against copies of itself
  in the simulator, useless as an opponent. Kept as a permanent league member for later runs
  (`--extra_pool`).
* **The shipped network** adds: a round that runs out of time is a loss for both (`--clock_penalty`), a cost
  for resting or scraping on surfaces (`--ground_cost`, `--slide_knock`), a cost per round fired that rises
  over the run and is higher with the enemy out of sight (`--shot_cost*`, `--blind_cost`), a cost for
  having the enemy in view and not shooting (`--idle_cost`), a bonus per hit (`--hit_bonus`), campers and
  patient peekers among the scripted sim pilots, and rounds that start out of sight (`--hidden_spawn`).
  The shipped run got some of these part-way (the shot costs from iteration 225 and 500, hidden starts from
  300); the command above applies them from the start.
* In the real game the frame can wedge where the simulator's ball slips through; `net_pilot.gd` backs off
  and, failing that, is marshalled to a pad, as the club pilots are.

## Limits to know about

* The simulator has no pickups, no special formats (hoop, shuttle, teams), no
  whoop-to-whoop collisions and treats the whoop as a 7 cm sphere. Contacts are
  made harsher and noisier than the game's rather than exact.
* An episode is one round with 25 to 50 s on the clock; the clock observation
  saturates at 40 s.
* If the gym's geometry, the flight tuning or the gun change, re-export
  `data/arena.json`, re-run the validation and parity checks, and expect to
  fine-tune (`train.py --resume`).

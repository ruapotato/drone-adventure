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
| `env.py` | The fast simulator: thousands of 1v1 duels on the GPU (flight, box collisions, pellets, line of sight, the range fan, observations, rewards). `OBS_LAYOUT` in this file is the observation specification. |
| `bots.py` | Six simple scripted sim pilots (passive, turret, strafer, chaser, peeker, camper). Not ports of `whoop.gd`. |
| `train.py` | PPO (our own compact implementation) with a curriculum and a league of frozen past versions. |
| `evaluate.py` | In the simulator: a checkpoint against every scripted style and league member. |
| `export_weights.py` | Checkpoint -> the JSON file `net_pilot.gd` loads. |
| `godot/duel.gd`, `run_duel.sh` | Headless duels in the real arena: The Net against club pilots' sheets or another network; results, soak flags, tracks, parity dumps. |
| `godot/ladder.gd`, `run_ladder.sh`, `ladder_table.py` | The whole ladder headless with a test pilot in the seat: difficulty curve and soak of every format. |
| `parity.py` | Rebuilds The Net's observations from raw game state with `env.py` and compares them (and the network's outputs) with what `net_pilot.gd` computed in the game. |
| `plots.py`, `summarise.py` | Learning curves, top-down tracks of real matches, and the results table from `duel.gd`'s OUT files. |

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
#    These are the settings of the shipped network (about one hour on an RTX 3090, 800 iterations).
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

## The pilot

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

### Not started: the general pilot (one net for any space and any gun)

The owner's direction after the manor run. Nothing below is built. Notes for whoever picks it up:

* **Inputs must be relative.** Drop absolute position (61..63), heading (64, 65), height (9) and the
  16 search points (76..91: venue-specific); keep everything in the heading / gun frames. More and longer
  rays (the 10 m fan is blind in a 52 m gallery), log-scaled. Route hints stay, each with a "no hint" flag,
  and with dropout in training so it also flies without a nav graph.
* **Rules as inputs**: ball speed, gravity, damage per hit over hit points, fire interval, heat limit /
  cooling (0 = none), shield size; randomise them per round, across and beyond the three rule rows. The
  simulator already reads all of them from one dictionary (`env.vr`), per process; they need to become
  per-duel tensors.
* **Per-duel geometry.** `env.Geometry` holds one set of boxes for every duel. A procedural generator needs
  boxes as (layouts, boxes, 3) tensors gathered by each duel's layout id in `raycast`, `_collide`, the pad /
  pickup / free-cell tables and `NavField` (one small route table per layout; the manor's takes a second to
  build). A few hundred layouts regenerated every so often is enough to stop memorising.
* **What tied the gym nets to the gym** (measured by the coordinator): they still dogfight when they see
  someone, but cannot find anyone in the manor and cannot loft a paintball.
* **Passivity** is the failure to watch for in big spaces: the first manor run (no route inputs) ended 68 %
  of its self-play rounds on the clock; with route inputs 20 %.
* Hold out The Glow Pit for a zero-shot test; the gym's `the_net.json` is the bar in the gym.
* For the open world later: no nav graph (hints masked), voxel terrain instead of boxes (rays only, which
  is why the inputs should already be rays plus relative vectors), other weapons (rules as inputs).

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

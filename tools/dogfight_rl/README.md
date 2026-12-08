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
| `godot/duel.gd`, `run_duel.sh` | Headless duels in the real arena: The Net against club pilots' sheets; results, soak flags, tracks, parity dumps. |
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

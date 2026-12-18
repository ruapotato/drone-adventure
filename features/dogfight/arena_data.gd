extends RefCounted
## Whoop Club Dogfights: who flies, what the ladder matches are, what the
## pickups do. Data only (features/dogfight/arena.gd runs it).

# --- Rules -------------------------------------------------------------------------
## Everyone's hit points (and what a repair kit gives back) are the sheets'
## figures times this: fights last long enough to break off and go for a kit.
const HP_SCALE := 1.5
const SEAT_HP := 100.0 * HP_SCALE   # the player's arena hit points
const PELLET_DAMAGE := 15.0
const SEAT_RADIUS := 0.4         # a 9 cm whoop, with a generous halo
const WHOOP_RADIUS := 0.42        # club whoops are flown with big LED hoods on
const ROUND_HIT_PAD := 0.25       # gun rounds count this close (drone.gun_hit_radius)
const PELLET_HIT_PAD := 0.25         # the same for everyone's rounds
const SEAT_PELLET_SPEED := 90.0   # fallback only: rounds fly at the airframe's shoot_speed
const TURBO_THRUST := 1.45        # turbo: on the player's drone and the club airframes alike
const TURBO_DRAG := 0.55
const RELAUNCH_TIME := 3.0
const PROTECT_TIME := 2.0
const ZONE_RADIUS := 3.6
const CARRY_SLOW := 0.75          # a club pilot carrying the shuttle flies this much slower

# --- How a pilot flies (whoop.gd) ---------------------------------------------------
## Every pilot flies the same airframe (the player's stock whoop, through
## features/flight/flight_model.gd): these are only how they move the sticks.
## Defaults; each pilot's row below overrides what makes them themselves.
## stick: how far the pilot pushes the tilt stick (1 = all 50 degrees).
## sharp: how hard they correct for how late their hands are (about 0.45 is
## tidy; 0.7 and up chases its own tail: overshoot, wobble, bobbing).
## lag / smooth: seconds for a decision to reach the sticks, and how slowly
## the hands move. comp: how well a bank is made up for
## with throttle (0..1). wobble (degrees of tilt) / bobble (thrust fraction):
## unsteady hands. margin: extra metres kept from obstacles. carry: share of
## speed kept through a corner. crash: chance a hard knock ends with the
## sticks let go and the whoop on the floor. attack: how bursts are flown,
## weights [peek from cover in aim mode, nose-down charge, orbit from below]. vert: how
## well the pilot gets below a target to use the gun's uptilt. gimbal: how
## much of the aim-mode gun-pitch stick they use. hold: degrees off the
## crosshair that still gets a trigger pull. dwell: extra seconds a burst
## may take. hide: seconds settled behind cover between peeks. expose: the
## longest a peek lasts. peeks: peeks from one edge before moving to another.
## duck: how readily they stay down (or pull back) while a gun is on them.
## nerve: hit points lost in one peek that sends them back. fov: half-angle
## of what they notice, degrees. (Also per pilot: speed = the speed they like to fly at, turn =
## the yaw rate they use, burst / gap = trigger discipline.)
const FLIGHT := {"stick": 0.85, "sharp": 0.45, "lag": 0.15, "smooth": 0.08, 
	"comp": 0.85, "wobble": 1.0, "bobble": 0.02, "margin": 0.8, "carry": 0.7, "crash": 0.1, "attack": [0.6, 0.2, 0.2],
	"vert": 0.5, "gimbal": 0.7, "hold": 4.0, "dwell": 2.0,
	"hide": 1.2, "expose": 2.2, "peeks": 2, "duck": 0.6, "nerve": 30.0, "fov": 100.0}

# --- Pilots ------------------------------------------------------------------------
## say: three lines the pilot "says" on the HUD (at the launch, when they knock
## you out, when you knock them out); text only, ready for a voice pass.
## hp, speed (the speed the pilot likes to fly at, m/s), turn (yaw rate, deg/s; the player: 291), err (aim error, deg), react (s),
## lead (0..1 how well the shot leads), burst (pellets), gap (s between bursts),
## range (standoff, m), cover / pickup (0..1:
## how readily the pilot breaks off to cover / goes for pickups), tell (s of
## white LED flash before a burst).
const PILOTS := {
	"wobbles": {"name": "Pip", "call": "WOBBLES", "color": Color(0.45, 1.0, 0.7),
		"say": ["Hi! Um, good luck! Please don't go easy on me. Or do. Either is fine.", "Oh no, sorry! Are you okay? That looked like it hurt.", "Eep! Okay. That's fair. That's totally fair."],
		"tag": "Got her first whoop on Tuesday. Says sorry when she hits you.",
		"stick": 0.56, "lag": 0.28, "smooth": 0.16, "sharp": 0.75, "comp": 0.45, "wobble": 4.0, "bobble": 0.06, "margin": 1.6, "carry": 0.4, "crash": 0.45, "attack": [0.85, 0, 0.15], "vert": 0.0, "gimbal": 0.8, "hold": 5.0, "dwell": 2.0,
		"hide": 2.2, "expose": 3.2, "peeks": 3, "duck": 0.4, "nerve": 45.0,
		"hp": 70.0, "speed": 3.4, "turn": 110.0, "err": 5.0, "react": 0.45, "lead": 0.8,
		"burst": 5, "gap": 1.4, "range": 6.0, "cover": 0.1, "pickup": 0.15, "tell": 0.6},
	"slowroll": {"name": "Grandpa Dale", "call": "SLOW ROLL", "color": Color(1.0, 0.62, 0.25),
		"say": ["No rush, young'un. The gym never closes.", "That's how we did it back when props were wood.", "Well, I'll be. Let me find my glasses."],
		"tag": "Flies in reading glasses. Never in a hurry, never rattled.",
		"stick": 0.60, "lag": 0.24, "smooth": 0.2, "sharp": 0.35, "comp": 0.85, "wobble": 1.0, "bobble": 0.02, "margin": 1.4, "carry": 0.5, "crash": 0.12, "attack": [0.9, 0, 0.1], "vert": 0.0, "gimbal": 0.9, "hold": 3.5, "dwell": 2.0,
		"hide": 1.8, "expose": 2.8, "peeks": 3, "duck": 0.5, "nerve": 40.0,
		"hp": 100.0, "speed": 3.6, "turn": 120.0, "err": 3.0, "react": 0.35, "lead": 0.9,
		"burst": 6, "gap": 1.2, "range": 8.0, "cover": 0.2, "pickup": 0.3, "tell": 0.5},
	"tater": {"name": "Tater", "call": "TATER", "color": Color(1.0, 0.88, 0.2),
		"say": ["Tot says I can't beat you. Tot says a lot of things.", "Did you see that? TOT. Did you SEE that?", "That one doesn't count. My battery was cold."],
		"tag": "Half of the twins. Shares one charger and zero strategy with Tot.",
		"stick": 0.90, "lag": 0.14, "smooth": 0.08, "sharp": 0.62, "comp": 0.65, "wobble": 2.5, "bobble": 0.04, "margin": 0.5, "carry": 0.9, "crash": 0.3, "attack": [0.7, 0.3, 0], "vert": 0.2, "hold": 5.0,
		"hide": 1.4, "expose": 2.6, "peeks": 2, "duck": 0.3,
		"hp": 85.0, "speed": 6.5, "turn": 200.0, "err": 4.0, "react": 0.35, "lead": 0.8,
		"burst": 6, "gap": 1.2, "range": 5.0, "cover": 0.05, "pickup": 0.45, "tell": 0.35},
	"tot": {"name": "Tot", "call": "TOT", "color": Color(1.0, 0.35, 0.3),
		"say": ["I'm the good twin. At flying. Probably.", "Ha! Tell Tater I got you first.", "Ow. Tater put you up to that, didn't he."],
		"tag": "The other half. Will chase anything that moves, including Tater.",
		"stick": 0.96, "lag": 0.14, "smooth": 0.08, "sharp": 0.66, "comp": 0.65, "wobble": 2.5, "bobble": 0.04, "margin": 0.5, "carry": 0.95, "crash": 0.35, "attack": [0.65, 0.35, 0], "vert": 0.2, "hold": 5.0,
		"hide": 1.4, "expose": 2.6, "peeks": 2, "duck": 0.3,
		"hp": 85.0, "speed": 6.8, "turn": 210.0, "err": 4.2, "react": 0.35, "lead": 0.8,
		"burst": 6, "gap": 1.3, "range": 4.5, "cover": 0.05, "pickup": 0.35, "tell": 0.35},
	"whistle": {"name": "Coach Brenda", "call": "WHISTLE", "color": Color(0.35, 0.65, 1.0),
		"say": ["My gym, my hoop, my rules. Rule one: have fun. Rule two: I win.", "And that is a foul on you. Take a lap.", "Good hustle! Shake it off, I'm coming back."],
		"tag": "It is her gym, and that is her hoop. The club has the keys whenever you like.",
		"stick": 0.80, "lag": 0.12, "smooth": 0.08, "sharp": 0.45, "comp": 0.85, "wobble": 1.0, "margin": 0.8, "carry": 0.7, "crash": 0.1, "attack": [0.8, 0.1, 0.1], "vert": 0.6, "gimbal": 0.9,
		"hide": 1.2, "expose": 2.2, "peeks": 2, "duck": 0.6,
		"hp": 100.0, "speed": 5.5, "turn": 190.0, "err": 3.5, "react": 0.3, "lead": 0.9,
		"burst": 6, "gap": 1.0, "range": 6.0, "cover": 0.2, "pickup": 0.4, "tell": 0.3},
	"noodle": {"name": "Mo", "call": "NOODLE", "color": Color(0.75, 0.45, 1.0),
		"say": ["You can't hit what you can't find.", "Peekaboo.", "How did you even see me?"],
		"tag": "Has never once been seen in the open. Lives behind the pool noodles.",
		"stick": 0.76, "lag": 0.11, "smooth": 0.08, "sharp": 0.45, "comp": 0.85, "wobble": 0.8, "margin": 0.7, "carry": 0.7, "crash": 0.08, "attack": [1, 0, 0], "vert": 0.6, "gimbal": 1.0,
		"hide": 1.0, "expose": 1.7, "peeks": 2, "duck": 0.8,
		"hp": 100.0, "speed": 5.5, "turn": 200.0, "err": 3.0, "react": 0.28, "lead": 0.9,
		"burst": 6, "gap": 0.9, "range": 9.0, "cover": 0.85, "pickup": 0.5, "tell": 0.25},
	"skeeter": {"name": "Skeeter", "call": "SKEETER", "color": Color(0.6, 1.0, 0.25),
		"say": ["Ready? Go! Too slow! Kidding, the countdown isn't done.", "Zoom! Got you on the way past!", "Whoa, okay, dizzy. Good shot!"],
		"tag": "Cannot sit still. Cannot fly still either.",
		"stick": 1.00, "lag": 0.08, "smooth": 0.05, "sharp": 0.62, "comp": 0.85, "wobble": 2.0, "bobble": 0.04, "margin": 0.5, "carry": 1.0, "crash": 0.2, "attack": [0.55, 0.35, 0.1], "vert": 0.7, "hold": 4.0,
		"hide": 0.8, "expose": 1.6, "peeks": 2, "duck": 0.6, "gimbal": 1.0,
		"hp": 90.0, "speed": 8.5, "turn": 260.0, "err": 4.2, "react": 0.22, "lead": 0.9,
		"burst": 6, "gap": 0.8, "range": 5.0, "cover": 0.3, "pickup": 0.5, "tell": 0.2},
	"pixel": {"name": "Priya", "call": "PIXEL", "color": Color(1.0, 0.45, 0.85),
		"say": ["Shield spawns in four seconds. Not that I'm telling you where.", "That was the triple shot. Lovely thing.", "Fine. But I'm taking the repair kit."],
		"tag": "Knows every pickup timer by heart. Hums the countdown.",
		"stick": 0.90, "lag": 0.08, "smooth": 0.06, "sharp": 0.5, "comp": 0.95, "wobble": 0.8, "margin": 0.6, "carry": 0.85, "crash": 0.07, "attack": [0.8, 0.05, 0.15], "vert": 0.8, "gimbal": 1.0,
		"hide": 0.8, "expose": 1.5, "peeks": 2, "duck": 0.8,
		"hp": 100.0, "speed": 7.0, "turn": 220.0, "err": 3.5, "react": 0.22, "lead": 0.95,
		"burst": 6, "gap": 0.8, "range": 7.0, "cover": 0.4, "pickup": 0.95, "tell": 0.2},
	"fridge": {"name": "Big Lou", "call": "THE FRIDGE", "color": Color(0.85, 0.9, 0.95),
		"say": ["Brought snacks. And eleven batteries. This may take a while.", "Sorry, friend. The lunchbox adds momentum.", "Dented the lunchbox! Now it's personal. Friendly personal."],
		"tag": "Flies a whoop with a tin lunchbox taped on top. It is full of batteries.",
		"stick": 0.64, "lag": 0.14, "smooth": 0.15, "sharp": 0.35, "comp": 0.85, "wobble": 0.6, "margin": 1.2, "carry": 0.5, "crash": 0.05, "attack": [0.8, 0.2, 0], "vert": 0.2, "gimbal": 0.9,
		"hide": 1.2, "expose": 2.6, "peeks": 3, "duck": 0.4, "nerve": 50.0,
		"hp": 120.0, "speed": 4.5, "turn": 150.0, "err": 3.0, "react": 0.3, "lead": 0.9,
		"burst": 8, "gap": 1.0, "range": 7.0, "cover": 0.1, "pickup": 0.4, "tell": 0.3},
	"knitpick": {"name": "Nana Jo", "call": "KNITPICK", "color": Color(1.0, 0.75, 0.75),
		"say": ["Don't mind me, dear. I'll just finish this row.", "One purl, one knockout.", "Oh, well done! You dropped a stitch on me there."],
		"tag": "Knits between rounds. Does not miss a stitch or much else.",
		"stick": 0.64, "lag": 0.08, "smooth": 0.1, "sharp": 0.42, "comp": 1.00, "wobble": 0.4, "bobble": 0.01, "margin": 1.0, "carry": 0.6, "crash": 0.03, "attack": [1, 0, 0], "vert": 0.3, "gimbal": 1.0, "hold": 2.5,
		"hide": 1.0, "expose": 1.4, "peeks": 2, "duck": 0.9,
		"hp": 100.0, "speed": 4.8, "turn": 200.0, "err": 2.2, "react": 0.2, "lead": 1.0,
		"burst": 5, "gap": 0.8, "range": 10.0, "cover": 0.5, "pickup": 0.45, "tell": 0.2},
	"net": {"name": "The Net", "call": "THE NET", "color": Color(0.95, 0.95, 1.0), "say": ["", "", ""], "tag": "Nobody taught it. It learned by fighting itself."},
	"blackout": {"name": "Odessa", "call": "BLACKOUT", "color": Color(0.3, 1.0, 1.0),
		"say": ["You made it to the top of the ladder. I'd tell you to watch closely, but, well.", "It's darker than it looks, isn't it?", "Lights up. That was a clean shot. Do it again."],
		"tag": "Three-time club champion. Brings her own light switch.", "night": true,
		"stick": 1.00, "lag": 0.04, "smooth": 0.03, "sharp": 0.5, "comp": 1.00, "wobble": 0.4, "bobble": 0.01, "margin": 0.5, "carry": 1.0, "crash": 0.01, "attack": [0.75, 0.1, 0.15], "vert": 0.9, "gimbal": 1.0, "hold": 2.5,
		"hide": 0.35, "expose": 1.5, "peeks": 3, "duck": 0.9, "nerve": 20.0,
		"hp": 125.0, "speed": 8.0, "turn": 250.0, "err": 1.2, "react": 0.14, "lead": 1.0,
		"burst": 8, "gap": 0.4, "range": 7.0, "cover": 0.55, "pickup": 0.7, "tell": 0.1},
	# The junior squad (survival waves): small, eager, easily bonked.
	"junior": {"name": "Junior Squad", "call": "JUNIOR", "color": Color(1.0, 0.8, 0.5),
		"say": ["Get the big kid!", "I got one! I GOT ONE!", "No fair, you're tall!"],
		"tag": "Eight years old, on a sugar rush.",
		"stick": 0.80, "lag": 0.22, "smooth": 0.1, "sharp": 0.7, "comp": 0.55, "wobble": 3.5, "bobble": 0.06, "margin": 0.6, "carry": 0.8, "crash": 0.4, "attack": [0.4, 0.6, 0], "vert": 0.1, "gimbal": 0.5, "hold": 5.0,
		"hide": 2.0, "expose": 3.0, "duck": 0.2,
		"hp": 30.0, "speed": 5.0, "turn": 190.0, "err": 7.0, "react": 0.5, "lead": 0.6,
		"burst": 4, "gap": 1.6, "range": 5.0, "cover": 0.0, "pickup": 0.1, "tell": 0.4},
	# The test stand-in for a middling human pilot in the player's seat.
	"human": {"name": "Test Pilot", "call": "YOU", "color": Color(1.0, 1.0, 1.0),
		"say": ["", "", ""],
		"tag": "", "stick": 0.84, "lag": 0.2, "smooth": 0.1, "sharp": 0.5, "comp": 0.85, "wobble": 1.5, "bobble": 0.03, "margin": 0.8, "carry": 0.7, "crash": 0.15, "attack": [0.5, 0.3, 0.2], "vert": 0.4, "gimbal": 0.7, "hold": 3.0, "dwell": 1.0,
		"hide": 2.5, "expose": 3.5, "peeks": 3, "duck": 0.3,
		"hp": 100.0, "speed": 6.5, "turn": 220.0, "err": 6.0, "react": 0.4, "lead": 0.6,
		"burst": 9, "gap": 0.5, "range": 7.0, "cover": 0.35, "pickup": 0.5, "tell": 0.0},
	# The yardstick for tuning: a skilled human who fights from cover in aim mode.
	"ace": {"name": "Test Ace", "call": "YOU", "color": Color(1.0, 1.0, 1.0),
		"say": ["", "", ""],
		"tag": "", "stick": 0.9, "lag": 0.08, "smooth": 0.05, "sharp": 0.5, "comp": 0.95, "wobble": 0.6, "bobble": 0.015, "margin": 0.6, "carry": 0.9, "crash": 0.04, "attack": [0.85, 0.05, 0.1], "vert": 0.7, "gimbal": 1.0, "hold": 3.0, "dwell": 1.5,
		"hide": 0.8, "expose": 1.8, "peeks": 2, "duck": 0.8, "nerve": 25.0,
		"hp": 100.0, "speed": 7.0, "turn": 240.0, "err": 2.0, "react": 0.2, "lead": 0.95,
		"burst": 8, "gap": 0.5, "range": 8.0, "cover": 0.6, "pickup": 0.6, "tell": 0.0},
	# A stronger yardstick still: 1 degree, 0.12 s, cover and aim mode.
	"expert": {"name": "Test Expert", "call": "YOU", "color": Color(1.0, 1.0, 1.0),
		"say": ["", "", ""],
		"tag": "", "stick": 0.9, "lag": 0.06, "smooth": 0.04, "sharp": 0.5, "comp": 0.95, "wobble": 0.6, "bobble": 0.015, "margin": 0.6, "carry": 0.9, "crash": 0.04, "attack": [0.85, 0.05, 0.1], "vert": 0.7, "gimbal": 1.0, "hold": 3.0, "dwell": 1.5,
		"hide": 0.5, "expose": 1.3, "peeks": 2, "duck": 0.8, "nerve": 25.0,
		"hp": 100.0, "speed": 7.0, "turn": 240.0, "err": 1.0, "react": 0.12, "lead": 0.95,
		"burst": 8, "gap": 0.5, "range": 8.0, "cover": 0.6, "pickup": 0.6, "tell": 0.0},
	# The owner's tactic as a test pilot: a long view, aim mode, shoot what shows, step back when hit.
	"camper": {"name": "Test Camper", "call": "YOU", "color": Color(1.0, 1.0, 1.0),
		"say": ["", "", ""],
		"tag": "", "stick": 0.9, "lag": 0.06, "smooth": 0.04, "sharp": 0.5, "comp": 0.95, "wobble": 0.6, "bobble": 0.015, "margin": 0.6, "carry": 0.9, "crash": 0.04, "attack": [0.85, 0.05, 0.1], "vert": 0.7, "gimbal": 1.0, "hold": 3.0, "dwell": 1.5,
		"hide": 0.5, "expose": 1.3, "peeks": 2, "duck": 0.8, "nerve": 25.0,
		"camper": true, "hp": 100.0, "speed": 7.0, "turn": 240.0, "err": 2.0, "react": 0.2, "lead": 0.95,
		"burst": 8, "gap": 0.5, "range": 8.0, "cover": 0.6, "pickup": 0.6, "tell": 0.0},
}
const JUNIOR_NAMES := ["BISCUIT", "PEANUT", "BOLT", "SPROUT", "ZIP", "MUFFIN", "DOODLE", "PICKLE", "BEAN", "COMET"]
const JUNIOR_COLORS := [Color(1.0, 0.8, 0.5), Color(0.6, 0.9, 1.0), Color(1.0, 0.6, 0.8), Color(0.7, 1.0, 0.6), Color(0.9, 0.7, 1.0)]

# --- Pickups -----------------------------------------------------------------------
## name, colour, what it does, seconds it lasts (0 = instant / until used).
const POWERUPS := {
	"rapid": {"name": "RAPID FIRE", "color": Color(1.0, 0.55, 0.15), "desc": "Double rate of fire", "time": 9.0},
	"triple": {"name": "TRIPLE SHOT", "color": Color(0.7, 0.4, 1.0), "desc": "Three pellets a pull, for 20 pulls", "time": 20.0, "shots": 20},      # `shots`: the effect is counted in trigger pulls, not seconds (fx.triple = pulls left; `time` is that count, for the bar)
	"shield": {"name": "BUBBLE SHIELD", "color": Color(0.3, 0.9, 1.0), "desc": "Soaks up 4 hits", "time": 25.0},
	"turbo": {"name": "TURBO", "color": Color(1.0, 0.92, 0.2), "desc": "More thrust, less drag", "time": 8.0},
	"repair": {"name": "REPAIR KIT", "color": Color(0.35, 1.0, 0.45), "desc": "+35 hit points", "time": 0.0},
	"seeker": {"name": "SEEKERS", "color": Color(1.0, 0.3, 0.6), "desc": "5 pellets that hunt", "time": 0.0},
	"bouncy": {"name": "BOUNCY BALLS", "color": Color(0.4, 0.6, 1.0), "desc": "Shots ricochet", "time": 10.0},
	"emp": {"name": "EMP RING", "color": Color(0.9, 0.95, 1.0), "desc": "Stuns whoops nearby", "time": 0.0},
	"mini": {"name": "MINI MODE", "color": Color(1.0, 0.6, 0.9), "desc": "Half the size, half the target", "time": 10.0},
}
const SHIELD_HITS := 4
const REPAIR_HP := 35.0
const SEEKER_AMMO := 5
const EMP_RADIUS := 9.0
const EMP_STUN := 1.8
const PICKUP_RESPAWN := 15.0
# --- Venues -----------------------------------------------------------------------
## Where a match is flown, and the rules that go with the place. The gym keeps the
## original rules (and the nets that learned them); the mansion is the big venue:
## tougher whoops, a standard gun that only chips and overheats, and pickups that
## are worth the trip. Everything that differs between venues is in these rows and
## read through rules(): the arena, every pilot, the HUD and the training simulator
## (tools/dogfight_rl exports these rows) all use the same numbers.
##   pellet_damage   hit points a standard round takes off
##   duel_target     knockouts that win a duel
##   duel_time       a duel's clock, seconds (0: each level's own target and clock, as the gym always had)
##   time_scale      other formats' clocks (and "won inside" star times) are multiplied by this
##   heat_max        rounds of continuous fire before the gun overheats (0: no heat)
##   heat_cool       heat lost per second, once heat_delay seconds have passed without a shot
##   heat_resume     an overheated gun fires again when its heat is back down to this
##   rapid_cools     RAPID FIRE also switches heat off while it lasts
##   shield_hits, repair_hp, respawn (seconds), pickups (what the spots hold)
##   all_spots       every pickup spot is in play in every format, holding any of `pickups`
##                   (false: a duel uses the first four spots, the rest six, and each level's own list)
##   pellet_speed    how fast a standard round leaves the gun, m/s, plus the shooter's forward speed
##                   (0: the airframe's own shoot_speed, as the gym always had)
##   pellet_gravity  m/s^2 downward on the round in flight (each tick: v.y -= g * dt, then it moves along v * dt)
##   pellet_life     seconds a round flies
##   paint           rounds are paintballs: they leave a glowing splat where they land and mark a whoop they hit
##   nets            weights files that were trained for this venue (the board's "Net version")
const VENUES := {
	"gym": {"name": "The Gym", "pellet_damage": 15.0, "duel_target": 2, "duel_time": 0.0, "time_scale": 1.5,
		"heat_max": 0.0, "heat_cool": 0.0, "heat_delay": 0.0, "heat_resume": 0.0,
		"rapid_cools": false, "shield_hits": 4, "repair_hp": 35.0, "respawn": 15.0, "all_spots": false,
		"pellet_speed": 0.0, "pellet_gravity": 0.0, "pellet_life": 1.6, "paint": false,
		"pickups": ["rapid", "triple", "shield", "turbo", "repair", "seeker", "bouncy", "emp", "mini"]},
	"mansion": {"name": "Creaky Manor", "pellet_damage": 8.0, "duel_target": 3, "duel_time": 480.0, "time_scale": 3.0,
		"heat_max": 26.0, "heat_cool": 5.0, "heat_delay": 0.35, "heat_resume": 7.0,
		"rapid_cools": true, "shield_hits": 10, "repair_hp": 50.0, "respawn": 20.0, "all_spots": true,
		"pellet_speed": 0.0, "pellet_gravity": 0.0, "pellet_life": 1.6, "paint": false,
		"pickups": ["rapid", "triple", "shield", "turbo", "repair", "emp", "mini"]},
	"neon": {"name": "The Glow Pit", "pellet_damage": 10.0, "duel_target": 3, "duel_time": 400.0, "time_scale": 2.5,
		"heat_max": 0.0, "heat_cool": 0.0, "heat_delay": 0.0, "heat_resume": 0.0,
		"rapid_cools": false, "shield_hits": 6, "repair_hp": 40.0, "respawn": 20.0, "all_spots": true,
		"pellet_speed": 45.0, "pellet_gravity": 6.0, "pellet_life": 2.2, "paint": true,
		"pickups": ["rapid", "triple", "shield", "turbo", "repair", "emp", "mini"]},
}
const VENUE_ORDER := ["gym", "mansion", "neon"]
## Formats that are only ever played in the gym. None now: the hoop and the
## shuttle matches left the ladder (the trained pilots only know how to fight).
const GYM_FORMATS := []


static func rules(venue: String) -> Dictionary:
	return VENUES.get(venue, VENUES["gym"])


const ALL_PICKUPS := ["rapid", "triple", "shield", "turbo", "repair", "seeker", "bouncy", "emp", "mini"]

# --- The ladder --------------------------------------------------------------------
## format: duel (rounds, first to `target`), ffa (first to `target` knockouts,
## everyone against everyone), team (the opponents hunt you together: `target`
## knockouts before you fall `lives` times), king (hold the hoop for `target`
## seconds), tag (carry the shuttle for `target` seconds), survival (last
## `time` seconds with `lives` relaunches).
## stars: one for winning, one each for the two extra conditions
## [kind, value]: "falls" (knocked out at most N times), "time" (won within N
## seconds), "acc" (at least N % of rounds on target), "kos" (at least N).
## The ladder is a tour: each match is flown in its own `venue` (the gym's
## simple hall first, then the Glow Pit's maze, then the manor's four floors),
## and the club pilots fly it at its own `level` (a DIFFICULTY index) unless the
## player picks another on the Challenges page. `need` is the lowest difficulty
## that still pays the reward and counts the match as won (default: `level`);
## a win below it opens the next match but pays nothing and marks nothing.
## `note`: a line kept when the venue rewrites a duel's rule.
const LEVELS := [
	{"id": "first_night", "venue": "gym", "level": 0, "title": "First Launch", "format": "duel", "who": ["wobbles"], "target": 2, "time": 150.0,
		"rule": "Duel. Knock Wobbles out twice.", "pickups": ["repair", "rapid", "shield"], "reward": 60,
		"stars": [["falls", 0], ["time", 60]]},
	{"id": "slow_and_steady", "venue": "gym", "level": 0, "title": "Slow and Steady", "format": "duel", "who": ["slowroll"], "target": 2, "time": 150.0,
		"rule": "Duel. First to two knockouts.", "pickups": ["repair", "rapid", "triple", "shield"], "reward": 80,
		"stars": [["falls", 0], ["time", 70]]},
	{"id": "double_trouble", "venue": "neon", "level": 1, "title": "Double Trouble", "format": "ffa", "who": ["tater", "tot"], "target": 3, "time": 180.0,
		"rule": "Free-for-all. First to three knockouts; the twins fight each other too.",
		"pickups": ["repair", "rapid", "triple", "shield", "turbo", "bouncy"], "reward": 100,
		"stars": [["falls", 1], ["time", 90]]},
	{"id": "noodle_duel", "venue": "mansion", "level": 1, "note": "Noodle uses every bit of cover, and the manor has a lot of it.", "title": "Hide and Seek", "format": "duel", "who": ["noodle"], "target": 2, "time": 180.0,
		"rule": "Duel. First to two knockouts. Noodle uses every bit of cover.",
		"pickups": ["repair", "seeker", "bouncy", "shield", "turbo"], "reward": 140,
		"stars": [["falls", 0], ["acc", 25]]},
	{"id": "junior_scramble", "venue": "neon", "level": 1, "title": "Junior Squad Scramble", "format": "survival", "who": ["junior"], "target": 0, "time": 100.0, "lives": 2,
		"rule": "Survive 100 seconds of the junior squad. You get two launches.",
		"pickups": ["repair", "rapid", "triple", "shield", "emp", "bouncy"], "reward": 160,
		"stars": [["kos", 8], ["falls", 0]]},
	{"id": "four_corners", "venue": "neon", "level": 2, "title": "Four Corners", "format": "ffa", "who": ["skeeter", "pixel", "fridge"], "target": 3, "time": 200.0,
		"rule": "Free-for-all, four whoops. First to three knockouts.",
		"pickups": ALL_PICKUPS, "reward": 250,
		"stars": [["falls", 2], ["time", 120]]},
	{"id": "tag_team", "venue": "mansion", "level": 2, "title": "Tag Team", "format": "team", "who": ["knitpick", "fridge"], "target": 3, "time": 180.0, "lives": 4,
		"rule": "Two against one. Three knockouts before they ground you four times.",
		"pickups": ALL_PICKUPS, "reward": 350,
		"stars": [["falls", 2], ["acc", 25]]},
	{"id": "lights_out", "venue": "mansion", "level": 2, "note": "The champion keeps switching the lights off.", "title": "Lights Out", "format": "duel", "who": ["blackout"], "target": 2, "time": 200.0, "twist": "blackout",
		"rule": "The champion. First to two knockouts, and she keeps switching the lights off.",
		"pickups": ALL_PICKUPS, "reward": 500,
		"stars": [["falls", 1], ["time", 140]]},
]
## The ladder's difficulty setting: how sharp the club pilots' hands and eyes
## are (whoop.gd scales aim error, reaction, stick lag, time in cover, peek
## length). Never the airframe, the gun or the hit points.
const DIFFICULTY := ["Club", "Pro", "Ace", "Unfair"]
## The Challenges page's difficulty row: -1 flies each match at its own level.
const LADDER_DEFAULT := -1
const REPEAT_REWARD := 0.1        # of the first-clear reward, at least 10
const STAR_BONUS := 30            # once per level, for the third star
const EXHIBITION_PER_KO := 3
const EXHIBITION_LIVES := 3
## Who may turn up in an Arcade match: every club pilot. How good they are is the difficulty setting.
const ARCADE_POOL := ["wobbles", "slowroll", "tater", "tot", "whistle", "noodle", "skeeter", "pixel", "fridge", "knitpick", "blackout"]
## Skill tiers (the test tools still use them; the Arcade page does not).
const TIERS := [
	["Rookies", ["wobbles", "slowroll", "tater", "tot"]],
	["Club night", ["whistle", "noodle", "skeeter", "tater", "tot"]],
	["Regulars", ["skeeter", "pixel", "fridge", "knitpick", "noodle"]],
	["Champions", ["blackout", "knitpick", "pixel", "skeeter"]],
	["The Net", ["net", "net", "net"]],
]


## The difficulty a ladder match is laid out for, and the lowest that still pays.
static func level_default(l: Dictionary) -> int:
	return clampi(int(l.get("level", 1)), 0, DIFFICULTY.size() - 1)


static func level_need(l: Dictionary) -> int:
	return clampi(int(l.get("need", level_default(l))), 0, DIFFICULTY.size() - 1)


static func level_venue(l: Dictionary) -> String:
	var v = str(l.get("venue", "gym"))
	return v if VENUES.has(v) else "gym"


static func level_index(id: String) -> int:
	for i in LEVELS.size():
		if LEVELS[i].id == id:
			return i
	return -1


static func fmt_time(s: float) -> String:
	var t = maxi(int(ceil(s)), 0)
	return "%d:%02d" % [t / 60, t % 60]


static func star_text(c: Array) -> String:
	match str(c[0]):
		"falls":
			return "Never knocked out" if int(c[1]) == 0 else "Knocked out at most %d time%s" % [int(c[1]), "" if int(c[1]) == 1 else "s"]
		"time":
			return "Won inside %s" % fmt_time(float(c[1]))
		"acc":
			return "%d %% of your rounds on target" % int(c[1])
		"kos":
			return "%d knockouts" % int(c[1])
	return ""

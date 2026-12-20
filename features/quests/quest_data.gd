extends RefCounted
## Side stories: every character, chain, step, reward and line of dialogue.
## The logic is in quests.gd; this file is all content and meant to be read
## (and edited) on its own.
##
## POSITIONS ("target specs"). Resolved at runtime, so the terrain decides
## the height:
##   [x, z]                         world x/z, on the ground
##   {"xz": [x, z], "h": 2}         world x/z, h metres above the ground
##   {"rel": [dx, dz], "h": 2}      offset from the spawn pad
##   {"npc": "hank", "h": 1}        where a character stands
##   {"structure": "silo", "off": [x, y, z]}   features/indoor building (+ offset)
##   {"landmark": "radio_tower", "h": 8}       features/exploration landmark
##   {"tower": "meadow_ridge", "h": 6}         campaign relay tower
##   {"cabin": 0}                   the n-th nearest log cabin to the pad
##   {"prop": "oak", "off": [x, y, z]}          one of the PROPS below
##   {"river": [x, z]}              the nearest river water to (x, z)
## "h" / "off".y are metres above the ground (or above the thing).
##
## STEP TYPES (every step: "title", optional "detail", "reward" crystals,
## "intro" lines said when the step starts, "done" lines said when it is
## completed). Lines are [speaker id, text]; speaker "" is the narrator.
## {title} in a line becomes the pilot's earned title (or "pilot").
##   talk     fly up to "npc" and press Interact; plays "lines". With
##            "radio": true the lines play over the radio, no visit needed.
##   goto     reach "at" within "radius". "search": radius of a fuzzy search
##            area shown instead of the exact spot. "fx": "tracks" / "bark".
##   deliver  pick up "item" at "from" (a target spec, often an npc), bring it
##            to "to" within "radius". "time": seconds (or "auto") from pickup.
##            "fragile": bumps allowed before it is ruined, "bump": the speed
##            change (m/s in one physics step) that counts as a bump.
##            "kind": parcel / cake / meds / spool / license (the look).
##            "claw": true - picked up with the grabber claw (aim, fire) and
##            let go over the pad, instead of hooked by flying over it.
##   photo    hover "dist" [min, max] metres from "at", camera on it, slower
##            than 1.8 m/s for "seconds". "when": golden / night / day.
##            "above": must be at least this many metres above the subject.
##   hold     stay within "radius" of "at" (or below "below_y") slower than
##            "max_speed" for "seconds".
##   land     touch down on "at" within "radius" and settle for a second.
##   gates    fly through "gates" (target specs with h) in order, within
##            "time" seconds of the first one. "radius" per ring.
##   collect  fly through every token in "items" (target specs).
##   escort   follow an "actor" (corgi / elk / glider) along "path" at
##            "speed", staying within "leash" m ("min": not closer, or it
##            spooks). "wait": the actor waits for you. "h": [start, end]
##            height above ground (gliders).
##   defeat   shoot down a "spawn" (probe) circling "at" ("life" hit points,
##            through world.hurt like everything else).
##   cond     waits for "cond" (see CONDITIONS) - the campaign and the hive.
## Any step may add "repair": true (a free full repair of the drone when it is
## completed; "repair_note" is the toast).
## Any step may add "props": [{"kind": ..., "at": spec}] that exist only
## while the step is active (kinds: pylon, or any set-piece kind).
##
## CONDITIONS (chain "unlock" and cond steps), all must hold:
##   "campaign": n      at least n campaign objectives completed (1 learned
##                      to fly, 2 Meadow relay, 3 video upgrade, 4 caves lit,
##                      5 Sky City relay, 6 Mothership)
##   "chains": [ids]    those chains finished
##   "hive_nodes": n    hive nodes destroyed
##   "boss": true       the Mothership is down
##   "heart": true      the Hive Heart is destroyed
##   "relay": id        that relay restored
##
## REWARDS (chain "reward", paid when the last step is done):
##   "crystals", "led" (COSMETICS id), "title" (pilot title), "perk" (PERKS id)

# --- Characters ------------------------------------------------------------------
# "attach": a job giver already on the pad (features/missions job_giver.gd,
# node name under the missions node). Interact talks to the side story when
# it has something to say, and to the normal job otherwise.
const CHARACTERS := {
	"kim": {"name": "Kim", "attach": "giver_parcel"},
	"pell": {"name": "Doc Pell", "attach": "giver_fragile"},
	"ray": {"name": "Coach Ray", "attach": "giver_race"},
	"hank": {"name": "Hank Henderson", "sub": "Farmer", "preset": "farmer", "seed": 5,
		"at": [46.0, 78.0]},
	"milo": {"name": "Milo", "sub": "Hank's grandson", "preset": "townsfolk", "seed": 11,
		"at": [63.0, 37.0], "scale": 0.68},
	"marge": {"name": "Uncle Marv", "sub": "Truth Seeker", "preset": "townsfolk", "seed": 21,
		"at": [99.0, 166.0], "hat": "foil"},
	"june": {"name": "June Okafor", "sub": "Photographer", "preset": "townsfolk", "seed": 33,
		"at": [196.0, 44.0]},
	"gus": {"name": "Gus", "sub": "Umpqua Hobby & Drone", "preset": "courier", "seed": 8,
		"shop": true, "at": [8.0, 44.0]},
}

## What the giver of a deliver step's item says if you talk to them.
const PICKUP_LINE := "It's right here. Hover over it to hook it on."
const CLAW_PICKUP_LINE := "It's right here. Grab it with your claw."

## Things that are only ever heard (radio, recipients).
const VOICES := {"ott": "Old Ott", "lorraine": "Lorraine Henderson", "crowd": "The crowd"}

## What a character says when they have nothing for you.
const IDLE := {
	"hank": ["Morning, {title}. Duchess says moo.", "Corn's high, prices are low. Same as ever.",
		"If you see Biscuit, no you didn't."],
	"milo": ["When I grow up I'm gonna be a drone.", "Grandpa says I can't have a jetpack until I'm nine.",
		"Do a flip! ... Wow."],
	"marge": ["They're watching. Not you. Well, maybe you.", "Hat's on. Brain's safe.",
		"The government says it's swamp gas. The swamp says otherwise."],
	"june": ["Light's flat right now. Come back at golden hour.", "Rule of thirds, {title}. Rule of thirds.",
		"Every barn in this county has a good side."],
	"gus": ["If it spins, I sell it. If it smokes, I fix it.", "Props are like socks. You'll go through a lot.",
		"Tiny Whoops are the gateway drug, {title}."],
}

# --- Set pieces placed in the world ----------------------------------------------
# kind: built by quest_props.gd. "at": world [x, z]. "yaw" in degrees.
## Milo's plane on the oak's long branch, oak-local: 0.7 m in from the tip,
## still below the bare branch and clear of the crown balls. Keep the
## milo_plane hold step's "off" equal to this.
const PLANE_POS := Vector3(5.4, 5.8, 0.84)

const PROPS := {
	"oak": {"kind": "oak", "at": [72.0, 30.0]},
	"trailer": {"kind": "trailer", "at": [106.0, 172.0], "yaw": -30.0},
	# Marv: "It's just north-east of my trailer" (106, 172; north is -z):
	# the site search stays within search_r of here.
	"crop": {"kind": "crop_circle", "at": [166.0, 112.0], "flatten": true, "search_r": 75.0, "show_after": ["marge_truth", 1]},
	"fair": {"kind": "fairground", "at": [96.0, 44.0], "flatten": true},  # level the ground: grandstand and banner floated on the slope
	"hay_gap": {"kind": "hay_gap", "at": [50.0, 18.0], "yaw": 0.0},
	"bale": {"kind": "target_bale", "at": [-24.0, 22.0]},
	"tripod": {"kind": "tripod", "at": [198.0, 42.0]},
}

# --- Cosmetics and perks ---------------------------------------------------------
## LED kits. "free": everyone has it (the shop's LOADOUT tab lists Off, the
## free basics, then every kit a side story gave you).
const FREE_LEDS := ["led_white", "led_blue", "led_red"]
const COSMETICS := {
	"led_white": {"name": "Basic White", "color": Color(1.0, 0.97, 0.92), "free": true},
	"led_blue": {"name": "Basic Blue", "color": Color(0.15, 0.35, 1.0), "free": true},
	"led_red": {"name": "Basic Red", "color": Color(1.0, 0.12, 0.08), "free": true},
	"led_parcel": {"name": "Parcel Orange", "color": Color(1.0, 0.55, 0.12)},
	"led_ribbon": {"name": "Blue Ribbon", "color": Color(0.2, 0.45, 1.0)},
	"led_corgi": {"name": "Corgi Gold", "color": Color(1.0, 0.8, 0.25)},
	"led_sunset": {"name": "Golden Hour Pink", "color": Color(1.0, 0.4, 0.6)},
	"led_shop": {"name": "Workbench Cyan", "color": Color(0.3, 0.95, 1.0)},
	"led_rainbow": {"name": "Milo's Rainbow", "color": Color(1, 1, 1), "rainbow": true},
	"led_probe": {"name": "Probe Green", "color": Color(0.35, 1.0, 0.35)},
	"led_foil": {"name": "Tinfoil Chrome", "color": Color(0.85, 0.9, 1.0), "shimmer": true},
}

## Applied once per drone instance, multiplying a drone field (like
## features/exploration's lost parts).
## Each sits in a "slot" of the shop's LOADOUT tab ("slot_name", and
## "stock": what is fitted without it), where it can be taken off and put
## back (quests.gd perk_slots / fit_perk).
const PERKS := {
	"field_kit": {"name": "Doc's Field Kit", "desc": "+20% recharge when landed",
		"field": "power_gain_at_rest", "value": 1.2,
		"slot": "charger", "slot_name": "Charge kit", "stock": "Stock charging"},
	"hummingbird": {"name": "Hummingbird Bearings", "desc": "-7% motor power draw",
		"field": "power_cost", "value": 0.93,
		"slot": "bearings", "slot_name": "Motor bearings", "stock": "Stock bearings"},
	"foil_cell": {"name": "Tinfoil-Lined Cell", "desc": "+6% battery capacity",
		"field": "max_power_cell", "value": 1.06,
		"slot": "cell_lining", "slot_name": "Cell lining", "stock": "Stock cell wrap"},
}

# --- Chains ----------------------------------------------------------------------
const CHAINS := [
	# ---------------------------------------------------------------- Kim
	{"id": "kim_special", "title": "Kim's Special Orders", "giver": "kim",
		"blurb": "The parcels that don't fit the normal routine.",
		"unlock": {"campaign": 1},
		"reward": {"crystals": 150, "led": "led_parcel"},
		"steps": [
			{"type": "talk", "npc": "kim", "title": "Talk to Kim",
				"lines": [["kim", "Psst. {title}. The normal jobs are on the board, but I've got some special orders."],
					["kim", "Nothing illegal. Just weird. First one: Hank's seed catalogue, to the old silo."],
					["kim", "He reads up there. Says it's the only place the cows can't judge him."]]},
			{"type": "deliver", "title": "Seed catalogue to the old silo", "item": "Seed catalogue",
				"kind": "parcel", "from": {"npc": "kim"}, "to": {"structure": "silo", "off": [0.0, 0.0, 6.0]},
				"radius": 2.5, "reward": 40,
				"detail": "Hover over the parcel to hook it, then lower it onto the green pad.",
				"done": [["hank", "Got it! Ooh, heirloom squash. Lorraine's gonna hate this."]]},
			{"type": "deliver", "title": "Anniversary cake to the Hendersons", "item": "Three-tier cake",
				"kind": "cake", "from": {"npc": "kim"}, "to": {"npc": "hank"}, "radius": 3.0,
				"fragile": 3, "bump": 2.6, "reward": 70,
				"detail": "Fragile! Fly smooth: three bumps and it's a smoothie.",
				"intro": [["kim", "Next: a three-tier anniversary cake for Hank and Lorraine. Buttercream."],
					["kim", "If it arrives as a smoothie I'm telling them it was you. Come grab it."]],
				"done": [["hank", "Forty years married, and not one cake by drone. Until now."]]},
			{"type": "deliver", "title": "Rush: fishing licence to Old Ott's cabin", "item": "Fishing licence",
				"kind": "license", "from": {"npc": "kim"}, "to": {"cabin": 0}, "radius": 4.0,
				"time": "auto", "reward": 90,
				"detail": "Season opens at noon and rain's coming. The clock starts at pickup.",
				"intro": [["kim", "Rush order! Old Ott's fishing licence. Season opens at noon."],
					["kim", "And the rain's rolling in off the Coast Range. Grab it and go."]],
				"done": [["ott", "Just in time! The trout won't know what hit 'em."]]},
			{"type": "talk", "npc": "kim", "title": "Tell Kim the news",
				"lines": [["kim", "Ott called. He cried a little. Says you're the fastest thing in Douglas County."],
					["kim", "Here, take this LED kit. Parcel Orange. Now people will see you coming."],
					["kim", "You're officially my favourite pilot. Don't tell the mailman."]]},
		]},
	# ---------------------------------------------------------------- Coach Ray
	{"id": "ray_academy", "title": "Coach Ray's Academy", "giver": "ray",
		"blurb": "Four drills and the Douglas County Fair race.",
		"unlock": {"campaign": 1},
		"reward": {"crystals": 250, "led": "led_ribbon", "title": "County Fair Champion"},
		"steps": [
			{"type": "talk", "npc": "ray", "title": "Talk to Coach Ray",
				"lines": [["ray", "Racing isn't about speed, kid. It's about control. Then speed. Mostly speed."],
					["ray", "Four drills. Nail 'em and I'll get you into the County Fair race."],
					["ray", "Drill one: the hover box. Eight seconds inside it. Gentle on the sticks."]]},
			{"type": "hold", "title": "Drill 1: hover in the box", "at": {"rel": [8.0, -19.0], "h": 3.0},
				"radius": 1.6, "seconds": 8.0, "max_speed": 1.6, "reward": 30, "box": true,
				"detail": "Stay inside the blue box, slow and steady.",
				"done": [["ray", "Steady as a fence post. Now land on the target on that hay bale."]]},
			{"type": "land", "title": "Drill 2: precision landing", "at": {"prop": "bale", "off": [0.0, 0.82, 0.0]},
				"radius": 0.5, "reward": 40,
				"detail": "Touch down dead centre on the target on top of the hay bale.",
				"done": [["ray", "Bullseye! Drill three: a figure-8 round the silo and my flag pole. Every ring."]]},
			{"type": "gates", "title": "Drill 3: figure-8 round the silo", "time": 60.0, "radius": 2.4,
				"reward": 60,
				"detail": "Through every ring in order. The clock starts at the first ring.",
				"props": [{"kind": "pylon", "at": {"structure": "silo", "off": [-24.0, 0.0, 0.0]}}],
				"gates": [{"structure": "silo", "off": [-12.0, 4.0, 0.0]}, {"structure": "silo", "off": [0.0, 4.5, -10.0]},
					{"structure": "silo", "off": [8.5, 5.0, 0.0]}, {"structure": "silo", "off": [0.0, 4.5, 10.0]},
					{"structure": "silo", "off": [-12.0, 4.0, 0.0]}, {"structure": "silo", "off": [-24.0, 4.0, 10.0]},
					{"structure": "silo", "off": [-34.0, 4.5, 0.0]}, {"structure": "silo", "off": [-24.0, 4.0, -10.0]},
					{"structure": "silo", "off": [-12.0, 4.0, 0.0]}],
				"done": [["ray", "Smooth lines! Last drill: the hay-bale gap by the barn. Thread the needle."]]},
			{"type": "gates", "title": "Drill 4: the hay-bale gap", "time": 30.0, "radius": 2.0,
				"reward": 80,
				"detail": "Through the ring, under the bar between the bales, and on through the rings.",
				"gates": [{"xz": [50.0, 34.0], "h": 1.6},
					{"prop": "hay_gap", "off": [0.0, 0.75, 0.0], "radius": 0.65},
					{"xz": [50.0, 4.0], "h": 2.5}, {"xz": [36.0, 18.0], "h": 3.5}],
				"done": [["ray", "That's a racer's gap. You're ready for the fair, kid."]]},
			{"type": "gates", "title": "Douglas County Fair race", "time": 42.0, "radius": 2.2,
				"reward": 120,
				"detail": "The fairground by the east field. Beat the clock, hear the crowd.",
				"intro": [["ray", "The fair's on! Fly to the fairground east of the barn. Start gate's by the grandstand."]],
				"gates": [{"prop": "fair", "off": [0.0, 2.5, -10.0]}, {"prop": "fair", "off": [16.0, 4.0, -20.0]},
					{"prop": "fair", "off": [28.0, 4.5, -6.0]}, {"prop": "fair", "off": [20.0, 3.0, 10.0]},
					{"prop": "fair", "off": [4.0, 2.5, 16.0]}, {"prop": "fair", "off": [-10.0, 4.0, 14.0]},
					{"prop": "fair", "off": [-18.0, 4.0, 6.0]}, {"prop": "fair", "off": [-16.0, 3.0, -8.0]},
					{"prop": "fair", "off": [0.0, 2.5, -10.0]}],
				"done": [["ray", "That's my pilot! Blue ribbon, County Fair Champion. Come see me at the pad, champ."]]},
			{"type": "talk", "npc": "ray", "title": "Collect your ribbon from Coach Ray",
				"lines": [["ray", "Here's your ribbon. And a blue LED kit, so everybody knows."],
					["ray", "I've coached a lot of pilots. You're the first one under ten centimetres."]]},
		]},
	# ---------------------------------------------------------------- Doc Pell
	{"id": "pell_rounds", "title": "Doc Pell's House Calls", "giver": "pell",
		"blurb": "A bloated heifer and a limping elk.",
		"unlock": {"campaign": 1},
		"reward": {"crystals": 120, "perk": "field_kit"},
		"steps": [
			{"type": "talk", "npc": "pell", "title": "Talk to Doc Pell",
				"lines": [["pell", "Hank's heifer Duchess ate a whole bag of apples. She's bloated like a parade balloon."],
					["pell", "Rush these drops to Hank. Fragile, and Duchess is not a patient cow."]]},
			{"type": "deliver", "title": "Rush the drops to Hank", "item": "Bloat drops", "kind": "meds",
				"from": {"npc": "pell"}, "to": {"npc": "hank"}, "radius": 3.0, "time": "auto",
				"fragile": 2, "bump": 3.0, "reward": 60,
				"detail": "Fragile and urgent. The clock starts at pickup.",
				"done": [["hank", "Duchess thanks you. Well, she burped. Same thing."]]},
			{"type": "talk", "npc": "pell", "title": "Report back to Doc Pell",
				"lines": [["pell", "Good. Now a favour for the county vet: a cow elk's limping past the north fields."],
					["pell", "Find her and get me a clear photo of that leg. Slow and steady, or she'll bolt."]]},
			{"type": "photo", "title": "Photograph the limping elk", "at": {"actor_spawn": "elk", "xz": [176.0, -150.0], "h": 1.4},
				"dist": [7.0, 25.0], "seconds": 3.0, "reward": 80, "spook": 5.0,
				"detail": "Out by the north fields. Hover 7-25 m away, camera on her.",
				"done": [["pell", "Got it. Swollen hock, left foreleg. She's heading for the water. Follow her for me."]]},
			{"type": "escort", "title": "Follow the elk to the river", "actor": "elk",
				"path": [{"xz": [176.0, -150.0]}, {"xz": [150.0, -146.0]}, {"xz": [124.0, -156.0]}, {"xz": [96.0, -152.0]}],
				"speed": 1.4, "leash": 32.0, "min": 5.0, "reward": 100,
				"detail": "Keep her in sight (within 32 m), but don't crowd her (5 m).",
				"done": [["pell", "She's drinking. The vet's on her way with a dart and a very large apple."]]},
			{"type": "talk", "npc": "pell", "title": "Back to Doc Pell",
				"lines": [["pell", "Fine work. Here: my old field kit. Your battery charges faster when you rest."],
					["pell", "Doctor's orders: land now and then. Even drones need a nap."]]},
		]},
	# ---------------------------------------------------------------- Hank
	{"id": "hank_biscuit", "title": "Where's Biscuit?", "giver": "hank",
		"blurb": "A corgi on the run, and the clues he left.",
		"unlock": {"campaign": 1},
		"reward": {"crystals": 150, "led": "led_corgi"},
		"steps": [
			{"type": "talk", "npc": "hank", "title": "Talk to Hank",
				"lines": [["hank", "Biscuit's run off again. Corgi. Short legs, long body, strong opinions."],
					["hank", "Last seen chasing a tractor. The tractor was winning."],
					["hank", "Start round the back of the big barn. He likes to dig there."]]},
			{"type": "goto", "title": "Search behind the big barn", "at": {"structure": "barn", "off": [-14.0, 0.0, 12.0]},
				"radius": 7.0, "search": 14.0, "fx": "tracks", "reward": 20,
				"detail": "Look for paw prints in the search area.",
				"done": [["", "Paw prints and a chewed boot, heading west toward the river."]]},
			{"type": "goto", "title": "Check the willow bank by the river", "at": {"xz": [-50.0, 128.0]},
				"radius": 7.0, "search": 16.0, "fx": "tracks", "reward": 20,
				"detail": "Careful: the river eats drones. Search the dry bank.",
				"done": [["", "Half a ham sandwich. Biscuit's been begging at the fishing spot."],
					["marge", "(radio) Is someone missing a sausage with legs? He's eating my tinfoil."]]},
			{"type": "goto", "title": "Uncle Marv's trailer", "at": {"npc": "marge"}, "radius": 10.0, "fx": "bark",
				"reward": 20, "detail": "Follow the barking south-east.",
				"done": [["marge", "There he is. Ate half my hat and a whole conspiracy theory. Take him home."]]},
			{"type": "escort", "title": "Walk Biscuit home to Hank", "actor": "corgi",
				"path": [{"npc": "marge", "off": [3.0, 0.0, 0.0]}, {"xz": [86.0, 140.0]}, {"xz": [70.0, 112.0]},
					{"xz": [56.0, 92.0]}, {"npc": "hank", "off": [2.0, 0.0, 1.0]}],
				"speed": 2.4, "leash": 20.0, "wait": true, "reward": 0,
				"detail": "Stay close (20 m): he waits for you, mostly. Squirrels permitting.",
				"done": [["hank", "BISCUIT! You absolute sausage."]]},
			{"type": "talk", "npc": "hank", "title": "Talk to Hank",
				"lines": [["hank", "Thank you, {title}. Lorraine would've had my hide. Again."],
					["hank", "Here, the boy found these lights in the truck. Gold, like Biscuit. Sort of."]]},
		]},
	# ---------------------------------------------------------------- June
	{"id": "june_golden", "title": "Golden Hour", "giver": "june",
		"blurb": "Aerial photos for Umpqua Valley Living.",
		"unlock": {"campaign": 1},
		"reward": {"crystals": 150, "led": "led_sunset"},
		"steps": [
			{"type": "talk", "npc": "june", "title": "Talk to June",
				"lines": [["june", "June Okafor, Umpqua Valley Living. My camera drone took a swim in the river."],
					["june", "I need aerials for the autumn issue. You fly, I take the credit. Kidding! Mostly."],
					["june", "First: the big barn at golden hour. That's the low sun, at dawn or dusk."]]},
			{"type": "photo", "title": "The big barn at golden hour", "at": {"structure": "barn", "off": [0.0, 4.0, 0.0]},
				"dist": [12.0, 45.0], "seconds": 3.0, "when": "golden", "reward": 50,
				"detail": "Wait for dawn or dusk, then frame the barn from 12-45 m.",
				"done": [["june", "Gorgeous. Next: the river from high above. Stay high, it's thirsty."]]},
			{"type": "photo", "title": "The Umpqua from above", "at": {"river": [-40.0, 60.0]},
				"dist": [15.0, 60.0], "above": 15.0, "seconds": 3.0, "reward": 50,
				"detail": "Look down on the river from at least 15 m above the water.",
				"done": [["june", "Ooh, moody. Now the Meadow Ridge relay at night, beacon and all."]]},
			{"type": "photo", "title": "Meadow Ridge relay at night", "at": {"tower": "meadow_ridge", "h": 6.0},
				"dist": [10.0, 45.0], "seconds": 3.0, "when": "night", "reward": 75,
				"detail": "After dark. The relay on the ridge north-east of the pad.",
				"done": [["june", "Spooky! Last one: the Old Radio Tower at golden hour. It's a long way out."]]},
			{"type": "photo", "title": "Old Radio Tower at golden hour", "at": {"landmark": "radio_tower", "h": 10.0},
				"dist": [15.0, 70.0], "seconds": 3.0, "when": "golden", "reward": 100,
				"detail": "Far to the south-east: you'll want a stronger video link or a relay.",
				"done": [["june", "That's the cover. Come by the hill, I've got something for you."]]},
			{"type": "talk", "npc": "june", "title": "See June on the hill",
				"lines": [["june", "Look! 'The Valley From Above, by June Okafor and a Very Small Drone.'"],
					["june", "Here, a pink LED kit. Golden Hour Pink. And drop by if you want odd jobs."]]},
		]},
	# ---------------------------------------------------------------- Gus
	{"id": "gus_workbench", "title": "Gus's Prototype", "giver": "gus",
		"blurb": "Scrap motors, magnet wire and a test flight.",
		"unlock": {"campaign": 1},
		"reward": {"crystals": 150, "led": "led_shop", "perk": "hummingbird"},
		"steps": [
			{"type": "talk", "npc": "gus", "title": "Talk to Gus outside the shop",
				"lines": [["gus", "I'm Gus. I build things that fly. Sometimes on purpose."],
					["gus", "I'm making a prototype, and I need old motors. There's scrap all over this farm."]]},
			{"type": "collect", "title": "Find 4 scrap motors around the farm", "reward": 50,
				"detail": "Glowing bits of junk near the silo, the house, the oak and the barn.",
				"items": [{"structure": "silo", "off": [6.0, 0.6, -5.0]}, {"structure": "house", "off": [-10.0, 0.6, 7.0]},
					{"prop": "oak", "off": [3.5, 0.6, 3.5]}, {"structure": "barn", "off": [14.0, 0.6, 14.0]}],
				"done": [["gus", "Perfect junk! Now I need magnet wire. Marv has a big spool. Don't ask him what for."]]},
			# Picked up with the grabber claw (playtest: it predated the claw and
			# was collected by touching it). Handing it over buys a free, full
			# service ("repair"): the new motors are tested on a drone in top shape.
			{"type": "deliver", "title": "Fetch magnet wire from Uncle Marv", "item": "Magnet wire spool",
				"kind": "spool", "from": {"npc": "marge"}, "to": {"npc": "gus"}, "radius": 3.0, "reward": 50,
				"claw": true, "repair": true,
				"repair_note": "Gus gave your whoop a free service while he was at it: props like new, battery full.",
				"detail": "Grab the spool at Marv's trailer, south-east, with the Grabber Claw (change tool with [weapon_next], aim, [fire]). Carry it to Gus and press [fire] over the green pad to let go.",
				"intro": [["marge", "(radio) Wire? Fine. I'll make a new hat. This one's getting a bit... receptive."]],
				"done": [["gus", "Copper! Give me a minute with the soldering iron."]]},
			{"type": "gates", "title": "Test-fly the Hummingbird prototype", "time": 50.0, "radius": 2.4,
				"reward": 100,
				"detail": "Up toward Bramble Hill and back. Gus is logging the numbers.",
				"intro": [["gus", "She's ready: lighter bearings, smarter ESC. Take her through the rings!"]],
				"gates": [{"rel": [28.0, -6.0], "h": 4.0}, {"rel": [60.0, -22.0], "h": 6.0}, {"rel": [96.0, -40.0], "h": 8.0},
					{"rel": [130.0, -44.0], "h": 10.0}, {"rel": [100.0, -58.0], "h": 7.0}, {"rel": [64.0, -40.0], "h": 5.0},
					{"rel": [30.0, -24.0], "h": 3.0}]},
			{"type": "talk", "npc": "gus", "title": "Report to Gus",
				"lines": [["gus", "Ninety-four percent efficiency! Keep the bearings, on the house."],
					["gus", "And a cyan LED kit. Tell your friends where you got it."]]},
		]},
	# ---------------------------------------------------------------- Milo
	{"id": "milo_plane", "title": "Milo's Plane", "giver": "milo",
		"blurb": "An RC plane stuck in the big oak.",
		"unlock": {"campaign": 1},
		"reward": {"crystals": 100, "led": "led_rainbow", "title": "Milo's Hero"},
		"steps": [
			{"type": "talk", "npc": "milo", "title": "Talk to Milo",
				"lines": [["milo", "My plane's stuck in the big oak! Grandpa says it's a 'tomorrow problem'."],
					["milo", "It's been tomorrow for three days. Can you bump it loose?"]]},
			{"type": "hold", "title": "Nudge the plane out of the oak", "at": {"prop": "oak", "off": [5.4, 5.8, 0.84], "rigid": true},  # == PLANE_POS
				"radius": 1.3, "seconds": 0.05, "max_speed": 99.0, "reward": 30, "fx": "plane",
				"detail": "It's dangling off the end of the long branch - just fly into it to knock it loose.",
				"done": [["milo", "It's falling! Oh no. Oh no, it's in pieces."]]},
			{"type": "collect", "title": "Pick up the plane's pieces", "reward": 50,
				"detail": "A wing, the propeller and the battery, under the oak.",
				"items": [{"prop": "oak", "off": [5.0, 0.5, -2.0]}, {"prop": "oak", "off": [-4.0, 0.5, 4.0]},
					{"prop": "oak", "off": [7.0, 0.5, 6.0]}],
				"done": [["milo", "Grandpa's got glue! Come back when you've got a sec."]]},
			{"type": "talk", "npc": "milo", "title": "Bring the pieces to Milo",
				"lines": [["milo", "Fixed! Mostly. When I throw it, follow it? It always gets lost."],
					["milo", "Three, two, one... GO!"]]},
			{"type": "escort", "title": "Follow Milo's glider", "actor": "glider",
				"path": [{"npc": "milo", "off": [0.0, 0.0, 2.0]}, {"xz": [80.0, 20.0]}, {"xz": [96.0, 0.0]},
					{"xz": [88.0, -22.0]}, {"xz": [66.0, -16.0]}],
				"speed": 4.5, "leash": 16.0, "h": [3.0, 0.4], "reward": 70,
				"detail": "Stay within 16 m of the glider until it lands.",
				"done": [["milo", "It landed! You found it! You're the best!"]]},
			{"type": "talk", "npc": "milo", "title": "Talk to Milo",
				"lines": [["milo", "You can be in my club. It's called Milo's Heroes. You're the only member."],
					["milo", "Members get rainbow lights. I made them myself. Mostly Grandpa made them."]]},
		]},
	# ---------------------------------------------------------------- Uncle Marv (story)
	{"id": "marge_truth", "title": "Marv I: Rings in the Alfalfa", "giver": "marge", "story": true,
		"blurb": "Something lands in Marv's field at night.",
		# Opens when the story sends the pilot to Marv (after Jinx's race).
		# Playtest: open from the start, it was often done early; then its last
		# line sent the pilot to Gus's shop while the story was still on the
		# relay and Jinx, and Marv's "come by my trailer" came after it all.
		"unlock": {"story": "meet_marge"},
		"reward": {"crystals": 150, "led": "led_probe"},
		"steps": [
			{"type": "talk", "npc": "marge", "title": "Talk to Uncle Marv",
				"lines": [["marge", "Don't let the hat fool you. It's tinfoil, not madness."],
					["marge", "Something's been landing in my alfalfa at night. Leaves rings. Big ones."],
					["marge", "Get me a picture from up high. It's just north-east of my trailer."]]},
			{"type": "photo", "title": "Photograph the crop circle from above", "at": {"prop": "crop"},
				"dist": [10.0, 45.0], "above": 12.0, "seconds": 3.0, "reward": 60,
				"detail": "Climb at least 12 m and look down at the rings.",
				"done": [["marge", "Seven rings! Seven! That's... well, it's more than six."],
					["marge", "Uh oh. One of their probes is buzzing my satellite dish. Shoot it down!"]]},
			{"type": "defeat", "title": "Shoot down the probe over Marv's trailer", "spawn": "probe",
				"at": {"prop": "trailer", "off": [0.0, 7.0, 0.0]}, "life": 6.0, "radius": 7.0, "reward": 80,
				"detail": "It's circling the trailer. Aim mode helps.",
				"done": [["marge", "Got it! It dropped glowy bits all over my yard. Gather them up."]]},
			{"type": "collect", "title": "Gather the probe's shards", "reward": 60,
				"detail": "Five glowing shards around the trailer.",
				"items": [{"prop": "trailer", "off": [6.0, 0.5, 3.0]}, {"prop": "trailer", "off": [-5.0, 0.5, 6.0]},
					{"prop": "trailer", "off": [-8.0, 0.5, -4.0]}, {"prop": "trailer", "off": [3.0, 0.5, -8.0]},
					{"prop": "trailer", "off": [10.0, 0.5, -3.0]}]},
			{"type": "talk", "npc": "marge", "title": "Bring the shards to Marv",
				"lines": [["marge", "Listen. They hum. Same pitch as the crystals you pick up. Same stuff."],
					["marge", "They're not mining this valley. I think they planted the crystals. Long, long ago."],
					["marge", "Which makes the Umpqua a farm. And us? We're the weeds."],
					["marge", "Spend those crystals on a stronger video link at Gus's shop. Whatever's down there, the hum hides it."]]},
		]},
	{"id": "marge_hive", "title": "Marv II: The Hum Below", "giver": "marge", "story": true,
		"blurb": "What grows the crystals.",
		# Only while the Queen lives: with her gone there is no hum to record.
		# (marge_after below pays out what this and Marv III would have.)
		"unlock": {"chains": ["marge_truth"], "campaign": 4, "heart": false},
		"stale": {"heart": true},
		"reward": {"crystals": 300},
		"steps": [
			{"type": "talk", "npc": "marge", "title": "Talk to Uncle Marv",
				"lines": [["marge", "You lit the caves! Then you heard it too. That hum, down deep."],
					["marge", "Get me a recording. Go below the dirt layer and hover still for eight seconds."]]},
			{"type": "hold", "title": "Record the hum underground", "below_y": -99.0, "seconds": 8.0,
				"max_speed": 1.5, "reward": 100,
				"detail": "Anywhere below 99 m deep. Hover still to record.",
				"done": [["marge", "(radio) Got it! Oh, I don't like that. There's something alive down there."]]},
			# Two nodes, not one: the first is the main story's own step, and
			# Marv's "come see me" played over Gus's call about the deep locks.
			{"type": "cond", "title": "Destroy two hive nodes", "cond": {"hive_nodes": 2},
				"detail": "Find the glowing hive nodes in the caves and destroy two of them.",
				"done": [["marge", "(radio) The hum skipped a beat! Come see me. Bring snacks."]]},
			{"type": "talk", "npc": "marge", "title": "Back to Marv's trailer",
				"lines": [["marge", "I slowed your recording right down. Listen. It's a heartbeat."],
					["marge", "The river seeps into the rock and the hive turns it into crystal. Like coral, but rude."],
					["marge", "And every few hundred years something comes to harvest it. Look up, {title}."]]},
				# ("Get that relay up in the Sky City" is cut: the story is still
				# underground or on Jinx's duel by then. Playtest.)
		]},
	{"id": "marge_harvest", "title": "Marv III: Harvest Moon", "giver": "marge", "story": true,
		"blurb": "The harvester, the heart, and the truth.",
		# Opens with the story's own harvester step. On the Sky City relay it
		# asked for a Mothership that does not fly until then (story.gd
		# mothership_ok), five story steps early.
		"unlock": {"chains": ["marge_hive"], "story": "harvester", "heart": false},
		"reward": {"crystals": 600, "led": "led_foil", "title": "Defender of the Umpqua", "perk": "foil_cell"},
		"steps": [
			{"type": "talk", "npc": "marge", "title": "Talk to Uncle Marv",
				"lines": [["marge", "The sky's covered. And look: the harvester. It's been up there all along."],
					["marge", "Above 750 metres. Bring it down. For the valley. And for my dish."]]},
			{"type": "cond", "title": "Bring down the Mothership", "cond": {"boss": true},
				"detail": "Get above 750 m (land in the cloud city and whistle: Harold throws you up there) and destroy the harvester.",
				"done": [["marge", "(radio) YOU DID IT! Forty years I've waited to say this: I TOLD YOU SO!"]]},
			# (No "find the Hive Queen" here: the story has Jinx's last lap and
			# the sentry gnats first, and Marv's own call after the gnats sends
			# the pilot down.)
			# (Skipped once the Queen is down: still waiting here then, "her
			# heart is still beating" would be about a dead Queen.)
			{"type": "talk", "npc": "marge", "title": "Celebrate with Marv", "skip": {"heart": true},
				"lines": [["marge", "But the hive's heart is still beating down there. It'll just call another one."]]},
			# ("pilot_day": the after-party waits for the party at the fair,
			# which it looks back on.)
			{"type": "cond", "title": "Defeat the Hive Queen", "cond": {"heart": true, "pilot_day": true},
				"detail": "Descend through the alien city's signal locks to the Queen's throne, layer 4, and stop her heart.",
				# Quiet: "come quick" played over the Glonk's "land and hold
				# still", the beam home to the fairground (story ENDING).
				"done": []},
			# Only reachable after the Queen, so after Pilot Day at the fair,
			# where the swarm's message has already played (story ENDING):
			# the small party after the big one. (It used to announce a
			# party and repeat the message. Playtest.)
			{"type": "talk", "npc": "marge", "title": "The after-party at Marv's", "party": true,
				"lines": [["marge", "It's quiet. No hum. First time since 1983."],
					["marge", "You heard the swarm at the fair? My dish caught it too. I've played it back forty times."],
					["marge", "The fair was for the valley. This one's just for us. And Hank. Hank brought cake."],
					["hank", "Lorraine made a cake. It came by drone."],
					["marge", "To {title}! Defender of the Umpqua!"]]},
		]},
	# The pilot finished the main story before Marv's own stories: one visit,
	# and the rewards those would have paid.
	# (After Pilot Day: the party first. "covers": the chapters it stands in
	# for, which count as done for completion, features/replay.)
	{"id": "marge_after", "title": "Marv: After the Hum", "giver": "marge", "story": true,
		"blurb": "It is quiet. Marv has things to say about that.",
		"unlock": {"chains": ["marge_truth"], "heart": true, "pilot_day": true, "not_chains": ["marge_hive", "marge_harvest", "marge_after_hum"]},
		"covers": ["marge_hive", "marge_harvest"],
		"reward": {"crystals": 900, "led": "led_foil", "title": "Defender of the Umpqua", "perk": "foil_cell"},
		"steps": [
			{"type": "talk", "npc": "marge", "title": "Talk to Uncle Marv",
				"lines": [["marge", "It's quiet. No hum. First time since 1983."],
					["marge", "I had jobs lined up for you. Record the hum. Bring down the harvester. You went and did it all without me."],
					["marge", "So take the lot. I was saving it for the end of the world, and it turns out it's just Tuesday."]]},
		]},
	# The same, for a pilot who did record the hum for him (Marv II) but not
	# Marv III: his "record the hum... without me" would be wrong.
	{"id": "marge_after_hum", "title": "Marv: After the Hum", "giver": "marge", "story": true,
		"blurb": "It is quiet. Marv has things to say about that.",
		"unlock": {"chains": ["marge_hive"], "heart": true, "pilot_day": true, "not_chains": ["marge_harvest", "marge_after"]},
		"covers": ["marge_harvest"],
		"reward": {"crystals": 900, "led": "led_foil", "title": "Defender of the Umpqua", "perk": "foil_cell"},
		"steps": [
			{"type": "talk", "npc": "marge", "title": "Talk to Uncle Marv",
				"lines": [["marge", "It's quiet. No hum. First time since 1983."],
					["marge", "So take the lot. I was saving it for the end of the world, and it turns out it's just Tuesday."]]},
		]},
	# ---------------------------------------------------------------- Odd jobs (repeatable)
	{"id": "june_daily", "title": "June's Shot of the Day", "giver": "june", "repeat": 240.0,
		"blurb": "A quick photo for June's blog. Once a day.",
		"unlock": {"chains": ["june_golden"]},
		"reward": {"crystals": 30},
		"steps": [
			{"type": "talk", "npc": "june", "title": "Ask June for a shot",
				"lines": [["june", "Today's blog shot: {subject}. Any light will do."]]},
			{"type": "photo", "title": "Shot of the day", "pick": "daily",
				"dist": [10.0, 50.0], "seconds": 3.0,
				"detail": "Frame it from 10-50 m and hold steady."},
			{"type": "talk", "npc": "june", "title": "Show June the shot",
				"lines": [["june", "Nice. That'll get at least nine likes. Same time tomorrow?"]]},
		]},
]

## Subjects for June's shot of the day: [name, target spec].
const DAILY_SUBJECTS := [
	["the old silo", {"structure": "silo", "off": [0.0, 6.0, 0.0]}],
	["the farmhouse", {"structure": "house", "off": [0.0, 3.0, 0.0]}],
	["the big oak", {"prop": "oak", "off": [0.0, 6.0, 0.0]}],
	["Marv's trailer", {"prop": "trailer", "off": [0.0, 2.0, 0.0]}],
	["the fairground", {"prop": "fair", "off": [0.0, 2.0, 0.0]}],
	["the big barn", {"structure": "barn", "off": [0.0, 4.0, 0.0]}],
]

# --- Story beats -----------------------------------------------------------------
# Radio lines, once per save, when "cond" first holds and the "after" chain
# is finished. A light thread between Marv's chapters.
const BEATS := [
	# (beat_meadow, "That relay you fixed is picking up chatter", is cut: the
	# Meadow relay is always fixed long before Marv's chapter ends, so it
	# played straight after his last line, about nothing. Playtest.)
	# (beat_cloud, "Going up to the floating city?", is cut too: it fired when
	# the Cloud Mast came back, straight after the call asking the pilot to
	# paint its markers first. Playtest.)
	# (Not once the Queen is gone: there is no hum left to get nervous.)
	{"id": "beat_nodes3", "after": "marge_hive", "cond": {"hive_nodes": 3, "heart": false},
		"lines": [["marge", "(radio) Three nodes down. The hum's getting nervous. So am I, honestly."]]},
	{"id": "beat_end", "after": "marge_harvest", "cond": {"chains": ["marge_harvest"]},
		"lines": [["june", "(radio) I got a photo of the party. Marv is dancing. Nobody tell him I posted it."]]},
]

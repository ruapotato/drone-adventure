extends RefCounted
## The main storyline: every act, step, radio call and credit line. The logic
## is in story.gd; this file is all content and meant to be read (and edited)
## on its own.
##
## THE STORY. Something under the Umpqua Valley is humming. The hum jams
## video links, draws odd lights at night, and people and cows go missing.
## It is a Hive Queen who took a wrong turn: she is tuning the valley's
## crystals into one big antenna to call her swarm for a lift home, and she
## thinks the cows are the local government. The Glonk (candy-city
## researchers who study other species' invasions) explain all this and hand
## over the key to her throne lock. Break the jewel in her chest - the
## transmitter - and the valley is quiet again.
##
## BOSSES AND TOOLS. Six fights from features/bosses sit on the spine, each
## handing over a tool, each followed by one short step that needs it:
##   (the claw everyone has)        -> put the relay's booster back
##   Jinx, race       -> pennant
##   Sky Hog One      -> Shock Pulse        -> jump-start the Sinkhole buoy
##   Jinx, duel       -> Paintball Launcher -> paint the Cloud Mast's markers
##   Gumbert          -> Anti-Grav Grapple  -> carry Gumbert home
##   Harold (Bigfoot) -> Squatch Whistle    -> get thrown at the sky
##   Jinx, last lap   -> Homing Darts       -> clear the Queen's sentry gnats
## The call after each gate teases the next unlock.
##
## STEPS are the spine, in order. A step is done when its "cond" holds; conds
## read only progress other features already save (see story.gd _cond), so an
## old save lands on the right step by itself. Every step also counts as done
## once the Queen is defeated, so nothing can block the ending.
##   campaign  the campaign objective that is the same task: while it is the
##             campaign's current objective the HUD shows the campaign card
##             under the story's heading instead of two cards.
##   beat      radio call when the step is completed (it sets up the next one)
##   key       the call is played even if the step was already done when the
##             story reached it
##   gift      inventory counters handed over on completion ("gift_from": who
##             the toast says they are from; the Glonk if not given)
##   past      the journal's "story so far" sentence
## Lines are [speaker, text], as in features/quests/quest_data.gd. Speakers
## are quest characters or CAST ids below; {title} is the pilot's title.
##
## Conds (all keys must hold; "any": [conds] = at least one):
##   campaign n, relay id, relays n, all_relays, chain_started id, chain_done id,
##   link n (vtx_tier + antenna_tier), nodes n, rescued n, rescued_id id,
##   finds n, all_finds, jobs n (Glonk research jobs), boss, heart,
##   beaten id (a features/bosses boss), gate id (a features/bosses tool gate),
##   near_glonk (beside Dr. Blip), layer n (inside hive layer n or deeper),
##   throne (link score opens the throne lock), ufo (a mini UFO is close)

const ACTS := ["", "Signal", "Underground", "Sky", "The Queen"]

## Voices that are not quest characters.
const CAST := {
	"blip": "Dr. Blip", "zib": "Prof. Zibbet", "moop": "Intern Moop", "dot": "Dot", "glorp": "Glorp",
	"mayor": "Mayor Hobbs", "swarm": "Unknown caller",
	"jinx": "Jinx", "skids": "Deputy Skids Malloy", "sheriff": "Sheriff Biggs", "gumbert": "Gumbert", "harold": "Harold",
	"above": "A voice from above",
}

## How many research jobs the Glonk want before they hand over the thesis
## key, and what it does: the throne lock asks for one less link score.
const THESIS_JOBS := 3
const THESIS_LOCK_BONUS := 1
const RESCUES_NEEDED := 3

const STEPS := [
	# ------------------------------------------------------------------ Act 1: Signal
	{"id": "first_flight", "act": 1, "title": "Get airborne", "campaign": "learn",
		"detail": "Take off from the home pad, hover, and land again.",
		"past": "You got a 9 cm Tiny Whoop off the pad while the whole valley's video was snow.",
		"cond": {"campaign": 1},
		"beat": [["gus", "(radio) You can fly! Good. Nobody else's video works. Mine's showing reruns of static."],
			["gus", "(radio) The relays went dark one by one. Start with Meadow Ridge. Follow the red beam."]]},
	{"id": "meadow", "act": 1, "title": "Restore the Meadow Ridge relay", "campaign": "meadow_relay",
		"detail": "The valley's video links are jammed. Bring the first relay back.",
		"past": "Meadow Ridge came back on the air, and so did a hum nobody could explain.",
		"cond": {"relay": "meadow_ridge"},
		"beat": [["gus", "(radio) Picture's back! Mostly. There's a hum under it. Sixty cycles and... something else."],
			["gus", "(radio) And the relay's signal booster shook loose. It's in the grass by the tower, blinking."],
			["gus", "(radio) Your whoop has a grabber claw. Change tools till you see it, fire to grab, carry it to the pad, fire to let go."]]},
	{"id": "claw_fuse", "act": 1, "title": "Put the relay's booster back",
		"detail": "Change tool with [weapon_next] until the corner of the screen says Grabber Claw. Press [fire] at the blinking booster to pick it up, carry it to the Meadow Ridge relay pad and press [fire] again to drop it.",
		"past": "You carried the relay's booster back with a claw the size of a clothes peg.",
		"cond": {"gate": "claw_fuse"},
		"beat": [["gus", "(radio) Booster's seated. Sharp as a tack! That claw carries anything lighter than a sandwich."],
			["jinx", "(radio) Cute claw work, rookie. I'm Jinx. This valley has ONE fast whoop, and it's pink."],
			["jinx", "(radio) Gate one's by your precious relay. Two laps. Winner gets my spare pennant. So: me."]]},
	{"id": "rival_race", "act": 1, "title": "Race Jinx round the relay",
		"detail": "Jinx, the valley's other FPV pilot, has set six gates round the Meadow Ridge relay. Fly to gate 1 and beat her over two laps.",
		"past": "A pink whoop called Mosquito lost a race to you and took it personally.",
		"cond": {"beaten": "rival_race"},
		"beat": [["jinx", "(radio) Okay. OKAY. Beginner's luck. Keep the pennant, I've got six. This isn't over, rookie."],
			["marge", "(radio) If you two are done: that hum has a NAME. Pilot! Come by my trailer. Leave the scepticism at home."]]},
	{"id": "meet_marge", "act": 1, "title": "Visit Uncle Marv's trailer",
		"detail": "Marv has a theory about the hum. Marv has a theory about everything, but this one has lights.",
		"past": "Uncle Marv, foil hat and all, said the lights over his alfalfa were not swamp gas.",
		"cond": {"any": [{"chain_started": "marge_truth"}, {"chain_done": "marge_truth"}]},
		"beat": []},
	{"id": "link_up", "act": 1, "title": "Upgrade your video link", "campaign": "antenna",
		"detail": "A stronger link cuts through the hum. Any VTX or antenna upgrade at Umpqua Hobby & Drone.",
		"past": "Gus sold you a better video link and called it 'an investment in not crashing'.",
		"cond": {"link": 1},
		"beat": [["gus", "(radio) Hear that? No, exactly. Whatever's jamming us, you can out-shout it now."]]},
	{"id": "first_contact", "act": 1, "title": "Find out what is landing in Marv's field",
		"detail": "Follow Marv's story: Rings in the Alfalfa.",
		"past": "You photographed the rings in the alfalfa and shot down a probe. Marv has not stopped saying 'I told you so'.",
		# (key: Marv's errands are often finished before the link upgrade can
		# be paid for, and this call is what sends the pilot to Main Street.)
		"cond": {"chain_done": "marge_truth"}, "key": true,
		"beat": [["hank", "(radio) Pilot? Hank. Bessie and Moolan are gone. Gate's shut. Just a ring in the grass."],
			["kim", "(radio) Bea never came back from her route. And Mayor Hobbs has been gone since Tuesday."], ["kim", "(radio) It took us till Thursday to notice."],
			["marge", "(radio) They're not gone UP, people. They're gone DOWN. Pilot: find a way under the valley."],
			["sheriff", "(radio) Sheriff Biggs. Something round and glowing just clamped onto my helicopter. It took off by itself. My deputy is still on the ground, holding his coffee."],
			["skids", "(radio) Skids here. I am NOT flying that. I'm in the parking lot. It's circling Main Street and it has armed the net."],
			["marge", "(radio) That's a probe riding it, like a tick on a dog! Pilot: get over Main Street and take a look."]]},
	{"id": "chopper", "act": 1, "title": "Investigate Sky Hog One over Sutherlin",
		"detail": "An alien probe has clamped onto the sheriff's helicopter, Sky Hog One, and flown off with it: it is circling Main Street with nobody aboard, while Deputy Skids watches from the ground. Fly to Main Street and take a look. If it turns on you: shoot the probe off the searchlight, jam the net launcher, then keep it chasing until it runs out of fuel. There is nobody in it to hurt.",
		"past": "A probe hijacked Sky Hog One. You shot it off the searchlight and ran the helicopter dry; it has been parked on Main Street ever since.",
		"cond": {"beaten": "chopper"},
		"beat": [["skids", "(radio) Sky Hog One is... parked. Out of fuel. On Main Street. Nobody in it, nobody hurt. Sheriff, I'd like to report a very good pilot."],
			["sheriff", "(radio) You got my helicopter back, drone. Most of it. Keep that glowing thing that fell off my searchlight. I don't want it."],
			["gus", "(radio) That alien gadget's a Shock Pulse now. One burst stuns everything near you. Good timing, too."],
			["gus", "(radio) I left a relay buoy at the Sinkhole east of the pad, so your video reaches underground. Battery's flat. Go jolt it."]]},
	{"id": "shock_gate", "act": 1, "title": "Jump-start the Sinkhole buoy",
		"detail": "Gus's relay buoy at the rim of the Sinkhole has a flat battery. Select the Shock Pulse (change tool with [weapon_next]), fly right up to the buoy and press [fire].",
		"past": "One shock pulse woke Gus's relay buoy, and half the frogs in the county.",
		"cond": {"gate": "shock_gate"},
		"beat": [["gus", "(radio) Buoy's alive! You'll have video all the way down. Dive into the Sinkhole and drop two beacons."],
			["jinx", "(radio) Heard you grounded a helicopter. Cute. I've got a paint launcher that'd look GREAT on you. Later, rookie."]]},
	# ------------------------------------------------------------------ Act 2: Underground
	{"id": "go_under", "act": 2, "title": "Carry your signal underground", "campaign": "caves",
		"detail": "Dive into a hive entrance (the Sinkhole east of the pad is closest) and drop 2 relay beacons once you are below -99 m: pause and select Drop relay beacon.",
		"past": "You followed the hum down a sinkhole and lit the dark with relay beacons.",
		"cond": {"any": [{"campaign": 4}, {"nodes": 1}, {"rescued": 1}]},
		# The two beacons the step asks for are spent in the shaft; the first
		# hive node is some 200 m of tunnel further in.
		"gift": {"relay_beacon": 3}, "gift_from": "Gus",
		"beat": [["gus", "(radio) Picture from under the ground! That's... that's a hallway. Somebody BUILT that."],
			["marge", "(radio) See the pulsing thing on the wall? A hive node. THAT's the hum. Shoot one."]]},
	{"id": "first_node", "act": 2, "title": "Destroy a hive node",
		"detail": "The nodes make the hum that jams the valley. Find one in the Entrance Warren and shoot it.",
		"past": "The first hive node popped, and for one second every TV in Sutherlin had a perfect picture.",
		"cond": {"any": [{"nodes": 1}, {"rescued": 1}]},
		"beat": [["marge", "(radio) The hum dipped! My fillings stopped tingling for a whole second."],
			["hank", "(radio) I heard mooing on your video, pilot. Deep down. I know that moo. That's Bessie."],
			["gus", "(radio) Those glowing doors read your video link. Deeper ones want link score 2. I run a shop."]]},
	{"id": "deep_link", "act": 2, "title": "Tune your link for the deep locks",
		"detail": "The signal lock to the Breeding Halls & Prisons wants a link score of 2 (VTX tier + antenna tier), or 2 relay beacons dropped beside it.",
		"past": "The deep signal locks parted for your link like automatic doors at the co-op.",
		"cond": {"any": [{"link": 2}, {"rescued": 1}]},
		"beat": [["gus", "(radio) Link score two. The locks will take that for a hive membership card. Go get our people."]]},
	{"id": "rescues", "act": 2, "title": "Free the captives",
		"detail": "Townsfolk and cows are caged in the hive's third layer. Shoot the glowing lock on each cage.",
		"past": "You started sending people home in beams of light. They came back with opinions about alien catering.",
		"cond": {"rescued": RESCUES_NEEDED},
		"beat": [["mayor", "(radio) Mayor Hobbs here. Everyone you freed says the same thing: something ABOVE is watching."],
			["june", "(radio) There's a city floating over the valley. Everyone said lens flare. It is not lens flare."],
			["gus", "(radio) No video reaches that high without the Cloud Mast relay. The one hanging over the valley."], ["gus", "(radio) Yes, hanging. Don't ask."],
			["jinx", "(radio) The Cloud Mast? That's MY hangout, rookie. You want it, you duel me for it. Airsoft. I flash before I shoot."]]},
	{"id": "rival_duel", "act": 2, "title": "Duel Jinx at the Cloud Mast",
		"detail": "Jinx is waiting at the floating Cloud Mast relay. Drone against drone: shoot her whoop, or dodge her bursts until her transmitter overheats.",
		"past": "You out-flew Jinx round the Cloud Mast. Her forfeit was her paint launcher, and most of her pride.",
		"cond": {"beaten": "rival_duel"},
		"beat": [["jinx", "(radio) Failsafe. FAILSAFE! Ugh. Fine. Forfeit's my paint launcher. Don't tag anything I wouldn't."],
			["jinx", "(radio) ...That was actually good flying. Don't let it go to your props."],
			["gus", "(radio) The mast is all yours. Hover on its pad and hold Interact."]]},
	# ------------------------------------------------------------------ Act 3: Sky
	{"id": "cloud_mast", "act": 3, "title": "Restore the Cloud Mast relay", "campaign": "sky_relay",
		"detail": "The floating relay above the valley carries your video up to the city in the sky. Hover on its pad and hold Interact.",
		"past": "The Cloud Mast lit up, and the log-cabin portals with it.",
		"cond": {"any": [{"relay": "cloud_mast"}, {"relay": "sky_city"}]},
		"beat": [["gus", "(radio) Cloud Mast is up! And every log cabin's fireplace just started glowing. Hang on, who's on my channel?"],
			["above", "(radio) Attention, small loud one. We observe from above. Your mast is invisible to us. Please colour it in."],
			["above", "(radio) Three marker panels hang round it. Paint all three. Any colour. We are partial to pink."]]},
	{"id": "paint_mast", "act": 3, "title": "Paint the Cloud Mast's markers",
		"detail": "Somebody above the valley cannot see the Cloud Mast. Select the Paintball Launcher (change tool with [weapon_next]) and hold [fire] to paint the three white marker panels floating round it.",
		"past": "You painted the Cloud Mast so loudly that it could be seen from orbit, which was the idea.",
		"cond": {"gate": "paint_mast"},
		"beat": [["above", "(radio) Markers visible. Splendid. Come up: the fireplaces of your log cabins are doors now."],
			["above", "(radio) Bring the claw. Something heavy is brewing up here, and there may be a grapple in it for you."],
			["gus", "(radio) I have no idea who that was. Fly into a log cabin's fireplace, I guess. That's a sentence I just said."]]},
	{"id": "sky_relay", "act": 3, "title": "Reach the city in the sky", "campaign": "sky_relay",
		"detail": "Fly into a log cabin's portal, then restore the Sky City relay on Peppermint Point, at the west end of the city.",
		"past": "You flew up a chimney and came out in a city made of dessert.",
		"cond": {"relay": "sky_city"},
		"beat": [["blip", "(radio) Attention, small loud one. This is Research Station Sucrose. We are the Glonk."],
			["blip", "(radio) We do not invade. We take notes on those who do. Come to Sprinkle Square."]]},
	{"id": "meet_glonk", "act": 3, "title": "Meet Dr. Blip in Sprinkle Square", "key": true,
		"detail": "The Glonk have been studying the hive for 212 days. They know why it is here.",
		"past": "Dr. Blip explained it: the Hive Queen is lost, homesick, and using the valley's crystals as a phone.",
		"cond": {"any": [{"near_glonk": true}, {"jobs": 1}]},
		"beat": [["blip", "(radio) We speak through your goggles. Easier than vocal cords. Now: the hive is our thesis."],
			["blip", "(radio) Its Queen is lost. She is tuning your crystals into an antenna to call her swarm. Hence: hum."],
			["zib", "(radio) She took the cows because she thinks they are your government. They have conceded nothing."],
			["blip", "(radio) The transmitter is the jewel in her chest. Our scan data can soften her throne lock."],
			["blip", "(radio) But the thesis is three research jobs short. Help my staff: the cyan ! around the station."]]},
	{"id": "research", "act": 3, "title": "Help the Glonk finish their thesis",
		"detail": "Do research jobs for the Glonk (cyan ! in the Candy City). Their scan data weakens the Queen's throne lock.",
		"past": "Three research jobs later the Glonk thesis was done, and they gave you the key it was really about.",
		"cond": {"jobs": THESIS_JOBS}, "key": true, "gift": {"relay_beacon": 2},
		"beat": [["blip", "(radio) The thesis is complete! 'Invasions, A Review. Chapter 9: This One Is Going Badly.'"],
			["blip", "(radio) The thesis key: her throne lock now opens at link score 2, not 3. And two beacons. Go."],
			["moop", "(radio) Um. Dr. Blip? Experiment 9 refilled itself again. And it's out. And it's in Sprinkle Square. And it's BIG."],
			["blip", "(radio) Gumbert. Small loud one: stop him before he dispenses on the thesis. He is only armoured in peppermint."]]},
	{"id": "confection", "act": 3, "title": "Stop Gumbert in Sprinkle Square",
		"detail": "Intern Moop's self-refilling gumball machine has got out, grown, and is handing out gumballs at speed. Shell first, then the glass, then the crank on its back.",
		"past": "Gumbert the gumball machine popped over Sprinkle Square, shrank to a metre, and said sorry.",
		"cond": {"beaten": "confection"},
		"beat": [["gumbert", "(radio) i am sorry. i only wanted everyone to have a gumball. i see now that it was too many gumballs."],
			["blip", "(radio) Contained! Your fee: the Anti-Grav Grapple. Your claw now lifts cows, cars and consequences."],
			["blip", "(radio) Speaking of which: he is four kilos of regret. Please carry him home to Intern Moop at Cocoa Falls."]]},
	{"id": "grapple_gate", "act": 3, "title": "Carry Gumbert home to Moop",
		"detail": "Little Gumbert is too heavy for a plain claw, but yours has the Anti-Grav Grapple now. Change tool to the Grabber Claw with [weapon_next], press [fire] at him in Sprinkle Square, carry him to Intern Moop at Cocoa Falls and press [fire] again over the ring.",
		"past": "You air-lifted four kilos of apologetic gumball machine back to its intern.",
		"cond": {"gate": "grapple_gate"},
		"beat": [["moop", "(radio) Gumbert! You're home! I'm putting a lock on your coin slot. A small one. A decorative one."],
			["dot", "(radio) Night shift here. Her ride, the harvester, still circles above 750 m. Your motors will take an age to climb that."],
			["zib", "(radio) Our survey lists one local with a suitable throwing arm. Species: Large Foot. Temperament: headache."],
			["marge", "(radio) BIGFOOT! I have CASTS! He's west of West Hollow and his name is Harold. Don't you shoot him, pilot. Make friends."]]},
	# ------------------------------------------------------------------ Act 4: The Queen
	{"id": "bigfoot", "act": 4, "title": "Make friends with Harold",
		"detail": "A Bigfoot lives in the woods west of the West Hollow relay, and the hum gives him a headache. Do not shoot him. Lead him to berries, dodge his game of tag, and find out what is bothering him.",
		"past": "You fed a Bigfoot, out-flew him at tag and pulled a hive shard out of his back. He has been waving ever since.",
		"cond": {"beaten": "bigfoot"},
		"beat": [["marge", "(radio) He's WAVING! Harold is WAVING at you! Forty years I've waited to see that."],
			["harold", "(radio) Hroo."],
			["marge", "(radio) He gave you a whistle! Land anywhere outdoors, hold Interact, and he'll come and throw you at the sky. Try it!"]]},
	{"id": "toss_gate", "act": 4, "title": "Whistle for Harold",
		"detail": "Land anywhere outdoors on the surface and hold Interact to blow the Squatch Whistle. Harold does the rest. Point your nose where you want to go.",
		"past": "A Bigfoot threw you a hundred metres straight up, as a favour.",
		"cond": {"gate": "toss_gate"},
		"beat": [["gus", "(radio) I had you on video the whole way up. I think my stomach is still on the pad."],
			["dot", "(radio) The harvester flies at night, above 750 m. Get thrown, then climb. Ground it."],
			["glorp", "(radio) The Sugar-Coat Cloak is in stock at the Sweet Spot. Her scouts cannot see dessert."],
			["jinx", "(radio) Did a SASQUATCH just yeet you? Respect. When that saucer's down, find me. I'm building something. It homes."]]},
	{"id": "harvester", "act": 4, "title": "Ground the harvester", "campaign": "mothership",
		"detail": "The Mothership is the Queen's lift home. Climb above 750 m at night and bring it down.",
		"past": "The harvester came down over the valley. It had been circling for 212 days looking for parking.",
		"cond": {"boss": true},
		"beat": [["dot", "(radio) Confirmed: the harvester has parked. Vertically. In several places."],
			["jinx", "(radio) You dropped a MOTHERSHIP? Okay. One last lap, rookie. Home pad. I shoot back this time."],
			["jinx", "(radio) Winner takes my prototype and goes to meet the Queen. So: probably me."]]},
	{"id": "rival_final", "act": 4, "title": "Jinx: last lap",
		"detail": "Jinx is waiting above the home pad. One lap of eight gates while she shoots back, then the fight. Win the lap and she starts the fight rattled.",
		"past": "Jinx lost the last lap, said you were better than her (once), and handed over the Homing Darts.",
		"cond": {"beaten": "rival_final"},
		"beat": [["jinx", "(radio) ...You're better than me. There. I said it. Once. Take the Homing Darts."],
			["jinx", "(radio) They're not finished. They're just unfair. Point at trouble and fire: each dart picks its own target."],
			["jinx", "(radio) Sentry gnats just boiled up out of the Sinkhole. Fast little things. Too fast for a gun. Perfect."]]},
	{"id": "darts_gate", "act": 4, "title": "Clear the Queen's sentry gnats",
		"detail": "Six sentry gnats circle the Sinkhole, too quick for the gun. Select the Homing Darts (change tool with [weapon_next]), face them and press [fire]: each dart hunts its own gnat, up to five at once.",
		"past": "Six sentry gnats met the Homing Darts. It was not a fair fight, and it was not meant to be.",
		"cond": {"gate": "darts_gate"},
		"beat": [["jinx", "(radio) SIX for six! Told you they were unfair. Go get her, rookie. I'll be on the pad. Watching. Not worried."],
			["marge", "(radio) Now she's stuck with her antenna. One call and ten more come. Go pull the plug, {title}."]]},
	{"id": "throne_lock", "act": 4, "title": "Open the Queen's throne lock",
		"detail": "The last signal lock, deep in the hive's third layer.",
		"past": "The last lock read your link, hesitated, and let you in.",
		"cond": {"any": [{"throne": true}, {"layer": 4}]}, "key": true,
		"beat": [["blip", "(radio) Your link will open the throne lock. We are watching by telescope. Moop made popcorn."],
			["hank", "(radio) Whole town's watching on Gus's shop TV. Duchess too. Give her heck. The Queen, I mean."]]},
	{"id": "queen", "act": 4, "title": "Defeat the Hive Queen",
		"detail": "Descend to the Queen's Throne, layer 4. Guards first, then the jewel in her chest: the transmitter.",
		"past": "You broke the jewel in the Queen's chest. The hum stopped. First quiet night since 1983.",
		"cond": {"heart": true}, "beat": []},
]

## Calls that are not steps: they fire once, in any order, whenever "cond"
## first holds ("after": not before this step is done).
const SIDE_BEATS := [
	{"id": "intro", "cond": {},
		"lines": [["gus", "(radio) Testing. Anybody? Gus, at Umpqua Hobby & Drone. Every video link in the valley is jammed."],
			["gus", "(radio) Something's humming on every channel. And there were lights over the alfalfa last night."],
			["gus", "(radio) If that little whoop on the pad still flies, pilot, you're the only eyes we've got."]]},
	{"id": "relays3", "cond": {"relays": 3},
		"lines": [["june", "(radio) Three relays! I can upload again. Last night's long exposure: seven lights. In formation."],
			["hank", "(radio) Could be geese."], ["june", "(radio) Hank. They were glowing."]]},
	{"id": "first_ufo", "after": "first_flight", "cond": {"ufo": true},
		"lines": [["gus", "(radio) Uh, pilot? That is NOT a weather balloon. Weather balloons don't lunge."],
			["marge", "(radio) A SCOUT! Side-step when it charges. And keep your crystals close. They can smell them."]]},
	{"id": "cap_farmer", "cond": {"rescued_id": "cap_farmer"},
		"lines": [["hank", "(radio) Dale just landed in his turnip patch in a beam of light! They made him judge mushrooms."],
			["hank", "(radio) He's at the fairground telling everybody. That one's on you, pilot. Thank you."]]},
	{"id": "cap_courier", "cond": {"rescued_id": "cap_courier"},
		"lines": [["kim", "(radio) BEA'S BACK! She still had the parcels! She apologised for the delay! To ME!"],
			["kim", "(radio) Your name's going on the depot wall. Employee of the Month. You don't work here. Don't care."]]},
	{"id": "cap_doctor", "cond": {"rescued_id": "cap_doctor"},
		"lines": [["pell", "(radio) Doc Pruitt is home. Mild dehydration, and a strong opinion about alien bedside manner."],
			["pell", "(radio) I've had to cover his rounds for a week. You have saved two doctors today, pilot."]]},
	{"id": "cap_coach", "cond": {"rescued_id": "cap_coach"},
		"lines": [["ray", "(radio) My cousin's back! Says he ran laps round his cage the whole time. That's family."],
			["ray", "(radio) First lap at the fairground's on me, champ. Every lap, actually."]]},
	{"id": "cap_kid", "cond": {"rescued_id": "cap_kid"},
		"lines": [["milo", "(radio) TIMMY'S BACK! He says the aliens have a DISCO and he's not even lying!"],
			["milo", "(radio) He wants to be a drone now too. I told him I called it first. But thanks. For real."]]},
	{"id": "cap_mayor", "cond": {"rescued_id": "cap_mayor"},
		"lines": [["mayor", "(radio) Mayor Hobbs, above ground! I held firm. I told them nothing. They asked nothing. But still."],
			["june", "(radio) He's already posing at the fairground. He insists on a photo of him thanking you."]]},
	{"id": "cow_bessie", "cond": {"rescued_id": "cow_bessie"},
		"lines": [["hank", "(radio) Bessie's home! Dropped out of a light beam by the trough, chewing like nothing happened."],
			["hank", "(radio) She says moo. I'm translating loosely, but it's 'thank you'."]]},
	{"id": "cow_moolan", "cond": {"rescued_id": "cow_moolan"},
		"lines": [["hank", "(radio) Moolan's back in the pasture. Got a little alien ear tag now. I'm leaving it. Looks official."],
			["lorraine", "(radio) Hank cried. Don't let him tell you he didn't. Bless you, pilot."]]},
	{"id": "all_home", "cond": {"rescued": 8},
		"lines": [["mayor", "(radio) By my count that is everyone. Six citizens, two cows. The hive's cages are empty."],
			["marge", "(radio) Every last one. I'm not crying, the foil's just reflecting in my eyes."]]},
	{"id": "finds5", "after": "go_under", "cond": {"finds": 5},
		"lines": [["marge", "(radio) A break room? Graffiti? A GNOME? Pilot, they're not monsters. They're... commuters."],
			["gus", "(radio) Somebody named Zorp is having a worse week than we are."]]},
	{"id": "job1", "after": "meet_glonk", "cond": {"jobs": 1},
		"lines": [["blip", "(radio) Your first data point is in the thesis. We spelled your name 'Insect, Loud'. Respectfully."]]},
]

## One short call for a save that is already part-way through (a save from
## before the story existed): where the story stands, by act. "post": the
## Queen is already defeated.
const CATCHUP := {
	1: [["gus", "(radio) Pilot, there you are. Recap: video's jammed, a hum on every channel, lights at night."],
		["gus", "(radio) You're the only one still flying. Your objective card knows what's next."]],
	2: [["marge", "(radio) For the record, {title}: the hum is a hive under the valley. It takes people. And cows."],
		["hank", "(radio) Bessie, Moolan, Dale, the mayor... all down there. Your card knows where to go next."]],
	3: [["gus", "(radio) Where we stand, {title}: a hive under the valley, a candy city over it. Answers: upstairs."],
		["june", "(radio) The researchers up there, the Glonk, know why the hive is here. Go and ask nicely."]],
	4: [["blip", "(radio) Summary, small loud one: the Queen is lost, and your valley is her antenna to call the swarm."],
		["marge", "(radio) The transmitter's the jewel in her chest. Everything else is done. Go finish it, {title}."]],
	"post": [["marge", "(radio) {title}! The hum's gone and the Queen's quiet. We put something up for you at the fairground."],
		["blip", "(radio) The Glonk have an embassy there now. It is a folding table. See your journal for more."]],
}

# --- The ending ---------------------------------------------------------------------
const ENDING := {
	# A few seconds after the Queen falls.
	"quiet": [["", "The hum stops. For the first time in forty years, the Umpqua Valley is quiet."],
		["marge", "(radio) ...Do you hear that? No. Exactly. NOTHING. {title}, you beautiful little bee."],
		["blip", "(radio) We are borrowing the hive's beam to bring you home. Grab your rocks, land, and hold still."]],
	"reminder": [["blip", "(radio) The beam is still warm. Land anywhere and hold still. The town is waiting at the fairground."]],
	# At the fairground.
	"party": [["crowd", "(radio) THERE! THAT'S THE DRONE! HIP HIP - "],
		["mayor", "(radio) On behalf of Sutherlin, I declare this the first annual Pilot Day!"], ["mayor", "(radio) There is a statue. Twenty times life size. So: about as tall as Milo."],
		["hank", "(radio) Lorraine made a cake. Bessie ate the first one. This is the second cake."],
		["milo", "(radio) I told EVERYBODY I knew you first. Do a flip! ... WOW."],
		["swarm", "(radio) ...kzzt... THIS IS THE SWARM. SORRY. WRONG VALLEY. KEEP THE ROCKS. WE COLLECT HER TUESDAY."],
		["blip", "(radio) The Glonk were to leave tonight. But we have discovered your 'county fair'. We are staying."],
		["marge", "(radio) To {title}! Small, loud, and OURS!"]],
}

## The roll over the fairground (the full credits are in the main menu).
const CREDITS := [
	"DRONE ADVENTURE", "",
	"A story in four acts", "Signal  ·  Underground  ·  Sky  ·  The Queen", "", "",
	"THE VALLEY", "Gus  ·  Uncle Marv  ·  Hank & Lorraine Henderson", "Milo  ·  June Okafor  ·  Kim  ·  Doc Pell  ·  Coach Ray", "",
	"ALSO FLYING", "Jinx (and Mosquito)  ·  Deputy Skids Malloy (and Sky Hog One)", "Sheriff Biggs  ·  Gumbert  ·  Harold", "",
	"HOME SAFE", "Farmer Dale  ·  Courier Bea  ·  Doc Pruitt", "Coach Ray's cousin  ·  Little Timmy  ·  Mayor Hobbs", "Bessie  ·  Moolan", "",
	"RESEARCH STATION SUCROSE", "Dr. Blip  ·  Prof. Zibbet  ·  Intern Moop (unpaid)", "Dr. Quarka  ·  Nib  ·  Glorp  ·  Dot  ·  and the Glonk", "",
	"THE HIVE", "Her Majesty the Queen (collected Tuesday)", "Zorp (break room)", "", "",
	"No cows were harmed.", "Two were mildly inconvenienced.", "",
	"The pilot was 9 centimetres across", "and that was plenty.", "", "",
	"Thank you for flying.", "", "The valley is still yours:", "new challenges are in your journal.",
]

# --- After the ending ---------------------------------------------------------------
## Chance that a surface night raid goes ahead once the Queen is gone.
const POST_RAID_CHANCE := 0.2

## What the townsfolk say once it is over (replaces their idle lines).
const POST_IDLE := {
	"hank": ["Quiet nights again. Duchess sleeps right through. So do I.", "Bessie won't stop telling the other cows about it. Moo this, moo that.",
		"I keep a light on in the barn for you, {title}. Fly through any time."],
	"milo": ["I'm gonna be a pilot AND a drone. Grandpa says pick one. No.", "Timmy says the alien disco is still open. Can we go? Can YOU go and film it?",
		"The statue's my favourite thing in the whole fair. I polished a prop."],
	"marge": ["Forty years of 'crazy Marv'. Now it's 'Marv was right'. I had a T-shirt made.", "Hat stays on. The swarm said Tuesday. They didn't say WHICH Tuesday.",
		"The dish only picks up baseball now. I miss the hum a little. Don't tell anyone."],
	"june": ["The fairground photo of you got more than nine likes. It got ELEVEN.", "Clear skies, no jamming, golden hour. I have run out of excuses.",
		"The Glonk asked for prints. They pay in sprinkles. I'm allowing it."],
	"gus": ["Video's clean across the whole valley. I've sold nine whoops this week. NINE.", "Kids ask for 'the hero build'. It's a stock whoop. I tell them it's the pilot.",
		"If it spins, I sell it. If it saves the valley, I put it in the window."],
	"zeep": ["The Glonk Embassy is open. Please take a number. The number is one.", "My report on the 'county fair': deep-fried everything. Nine out of ten. We are staying.",
		"The hive is quiet. Zorp sends regards, and asks if anyone found his coffee machine.", "Earth cows remain undefeated in negotiation. We are studying their technique."],
}

## Returned captives at the fairground: [fair-local x, z], subtitle, lines.
const RETURNEES := {
	"cap_farmer": {"off": [-13.0, -9.0], "sub": "Home from the hive", "lines": ["They made me judge a mushroom contest. I gave first prize to the door. Thank you, pilot.",
		"Hank's still got my mower. Some things even a rescue can't fix."]},
	"cap_courier": {"off": [-15.0, -6.0], "sub": "Back on her route", "lines": ["I delivered three parcels in the hive before you got me out. Old habits. Thank you!",
		"Kim put your name on the depot wall. It's the only one spelled right."]},
	"cap_doctor": {"off": [-16.0, -3.0], "sub": "Practising again", "lines": ["Professional opinion: you're a very good pilot. Thank you. Never again, please.",
		"The aliens take no vitamins whatsoever. Explains a lot."]},
	"cap_coach": {"off": [-16.0, 0.0], "sub": "Ran laps in a cage", "lines": ["Forty laps a day in a two-metre cage. Tight turns. You'd have loved it. Thanks, champ.",
		"Ray says you're faster than me now. Ray says a lot of things. He's right."]},
	"cap_kid": {"off": [-15.0, 3.0], "sub": "Saw the alien disco", "scale": 0.66, "lines": ["You shot the lock and it went PCHOO and I was in my yard! Thank you! Do it again!",
		"I'm gonna be a drone when I grow up. Milo says he called it. We can both be drones."]},
	"cap_mayor": {"off": [-3.0, -12.5], "sub": "Mayor of Sutherlin (still)", "lines": ["On behalf of the town, and personally, as a man who was in a cage: thank you, pilot.",
		"I have proposed a holiday in your honour. The vote was unanimous. The cows abstained."]},
}
## The cows go home to Hank's pasture: offsets from Hank, in metres.
const COWS := {"cow_bessie": {"off": [7.0, 5.0], "tag": "Bessie\nhome, unimpressed"}, "cow_moolan": {"off": [10.5, 3.0], "tag": "Moolan\nhas an alien ear tag now"}}

## The Glonk who stay: an embassy (a folding table) at the fairground.
const ZEEP := {"name": "Attaché Zeep", "sub": "Glonk Embassy (a folding table)", "off": [14.0, -8.0]}
const STATUE_OFF := [-17.0, 12.0]
const BANNER_OFF := [0.0, 21.0]

## Post-game challenges: each pays once. Already done when the story ends =
## ticked off without fuss.
const POST := [
	{"id": "all_home", "title": "Nobody left behind", "reward": 400, "cond": {"rescued": 8},
		"detail": "Free every captive still in the quiet hive: six townsfolk and two cows.",
		"lines": [["mayor", "(radio) The census is complete: everyone home. I have rounded the cows up. Statistically, I mean."]]},
	{"id": "curator", "title": "Curator of the Hive", "reward": 300, "cond": {"all_finds": true},
		"detail": "Find every curiosity in the alien city. The Glonk want a full catalogue.",
		"lines": [["zib", "(radio) A complete catalogue of hive curiosities! I shall publish it. You are in the footnotes."]]},
	{"id": "thesis", "title": "Honorary Glonk, First Class", "reward": 300, "cond": {"jobs": 5},
		"detail": "Finish all five Glonk research jobs in the Candy City.",
		"lines": [["blip", "(radio) All five studies complete. You are now an Honorary Glonk, first class. The hat is edible."]]},
	{"id": "harvester", "title": "No Parking", "reward": 200, "cond": {"boss": true},
		"detail": "The harvester still circles above 750 m at night, waiting for a Queen who is not coming. Bring it down.",
		"lines": [["dot", "(radio) The harvester is down. I have logged it as 'parked'. My shift is finally quiet."]]},
	{"id": "valley_lit", "title": "Every Light in the Valley", "reward": 500, "cond": {"all_relays": true},
		"detail": "Restore every relay, from the canyon Narrows to Windy Summit. Clean video, coast to canyon.",
		"lines": [["gus", "(radio) Every relay in the county is green. Your feed, canyon to coast. Best channel on TV."]]},
]

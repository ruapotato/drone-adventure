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
##   gift      inventory counters handed over on completion
##   past      the journal's "story so far" sentence
## Lines are [speaker, text], as in features/quests/quest_data.gd. Speakers
## are quest characters or CAST ids below; {title} is the pilot's title.
##
## Conds (all keys must hold; "any": [conds] = at least one):
##   campaign n, relay id, relays n, all_relays, chain_started id, chain_done id,
##   link n (vtx_tier + antenna_tier), nodes n, rescued n, rescued_id id,
##   finds n, all_finds, jobs n (Glonk research jobs), boss, heart,
##   near_glonk (beside Dr. Blip), layer n (inside hive layer n or deeper),
##   throne (link score opens the throne lock), ufo (a mini UFO is close)

const ACTS := ["", "Signal", "Underground", "Sky", "The Queen"]

## Voices that are not quest characters.
const CAST := {
	"blip": "Dr. Blip", "zib": "Prof. Zibbet", "moop": "Intern Moop", "dot": "Dot", "glorp": "Glorp",
	"mayor": "Mayor Hobbs", "swarm": "Unknown caller",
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
			["marge", "(radio) That hum has a NAME, Gus. Pilot! Come by my trailer. Leave the scepticism at home."]]},
	{"id": "meet_marge", "act": 1, "title": "Visit Aunt Marge's trailer",
		"detail": "Marge has a theory about the hum. Marge has a theory about everything, but this one has lights.",
		"past": "Aunt Marge, foil hat and all, said the lights over her alfalfa were not swamp gas.",
		"cond": {"any": [{"chain_started": "marge_truth"}, {"chain_done": "marge_truth"}]},
		"beat": []},
	{"id": "link_up", "act": 1, "title": "Upgrade your video link", "campaign": "antenna",
		"detail": "A stronger link cuts through the hum. Any VTX or antenna upgrade at Umpqua Hobby & Drone.",
		"past": "Gus sold you a better video link and called it 'an investment in not crashing'.",
		"cond": {"link": 1},
		"beat": [["gus", "(radio) Hear that? No, exactly. Whatever's jamming us, you can out-shout it now."]]},
	{"id": "first_contact", "act": 1, "title": "Find out what is landing in Marge's field",
		"detail": "Follow Marge's story: Rings in the Alfalfa.",
		"past": "You photographed the rings in the alfalfa and shot down a probe. Marge has not stopped saying 'I told you so'.",
		"cond": {"chain_done": "marge_truth"},
		"beat": [["hank", "(radio) Pilot? Hank. Bessie and Moolan are gone. Gate's shut. Just a ring in the grass."],
			["kim", "(radio) Bea never came back from her route. And Mayor Hobbs has been gone since Tuesday."], ["kim", "(radio) It took us till Thursday to notice."],
			["marge", "(radio) They're not gone UP, people. They're gone DOWN. Pilot: find a way under the valley."]]},
	# ------------------------------------------------------------------ Act 2: Underground
	{"id": "go_under", "act": 2, "title": "Carry your signal underground", "campaign": "caves",
		"detail": "Dive into a hive entrance (the Sinkhole east of the pad is closest) and drop 2 relay beacons below 99 m.",
		"past": "You followed the hum down a sinkhole and lit the dark with relay beacons.",
		"cond": {"any": [{"campaign": 4}, {"nodes": 1}, {"rescued": 1}]},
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
			["gus", "(radio) No video reaches that high without the Cloud Mast relay. The one hanging over the valley."], ["gus", "(radio) Yes, hanging. Don't ask."]]},
	# ------------------------------------------------------------------ Act 3: Sky
	{"id": "cloud_mast", "act": 3, "title": "Restore the Cloud Mast relay", "campaign": "sky_relay",
		"detail": "The floating relay above the valley carries your video up to the city in the sky. Hover on its pad and hold Interact.",
		"past": "The Cloud Mast lit up, and the log-cabin portals with it.",
		"cond": {"any": [{"relay": "cloud_mast"}, {"relay": "sky_city"}]},
		"beat": [["gus", "(radio) Cloud Mast is up! And every log cabin's fireplace just started glowing. That's your way up."]]},
	{"id": "sky_relay", "act": 3, "title": "Reach the city in the sky", "campaign": "sky_relay",
		"detail": "Fly into a log cabin's portal, then restore the Sky City relay on the south edge of the city.",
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
			["dot", "(radio) Night shift here. Her ride, the harvester, still circles above 750 m. Ground it first."],
			["glorp", "(radio) The Sugar-Coat Cloak is in stock at the Sweet Spot. Her scouts cannot see dessert."]]},
	# ------------------------------------------------------------------ Act 4: The Queen
	{"id": "harvester", "act": 4, "title": "Ground the harvester", "campaign": "mothership",
		"detail": "The Mothership is the Queen's lift home. Climb above 750 m at night and bring it down.",
		"past": "The harvester came down over the valley. It had been circling for 212 days looking for parking.",
		"cond": {"boss": true},
		"beat": [["dot", "(radio) Confirmed: the harvester has parked. Vertically. In several places."],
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
	"THE VALLEY", "Gus  ·  Aunt Marge  ·  Hank & Lorraine Henderson", "Milo  ·  June Okafor  ·  Kim  ·  Doc Pell  ·  Coach Ray", "",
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
	"marge": ["Forty years of 'crazy Marge'. Now it's 'Marge was right'. I had a T-shirt made.", "Hat stays on. The swarm said Tuesday. They didn't say WHICH Tuesday.",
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

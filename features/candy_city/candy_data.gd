extends RefCounted
## Words and numbers for the Candy City: the researchers, their jobs, the
## rival candy drones, the Easter eggs. Positions are in city space (the
## "city" node under world/city_loader: world = city + (0, 450, 0)).
##
## Economy (docs/ECONOMY.md): everything here pays ONCE per save. Jobs 580,
## first race wins 730, Easter eggs ~1200 (250 of it the jawbreaker; the 13
## toys ~200, the 32 house secrets ~300), prize candy ~500. Race repeats pay only for seconds beaten off your own best.

# --- Islands: id -> [centre of the deck top, radius, frosting colour, name] ----------
const ISLANDS := {
	"plaza": [Vector3(0, -4, -6), 27.0, Color(1.0, 0.6, 0.78), "Sprinkle Square"],
	"river": [Vector3(-72, -8, -58), 32.0, Color(0.55, 0.92, 0.72), "Cocoa Falls"],
	"market": [Vector3(-135, -13, 0), 30.0, Color(1.0, 0.88, 0.45), "Gingerbread Row"],
	"mast": [Vector3(-160, -9, -100), 16.0, Color(0.55, 0.78, 1.0), "Peppermint Point"],
	"heights": [Vector3(-70, 3, 42), 26.0, Color(0.78, 0.62, 1.0), "Layer Cake Heights"],
	"lab": [Vector3(62, 2, 22), 20.0, Color(0.5, 0.85, 1.0), "The Observation Deck"],
	"speedway": [Vector3(48, -2, -62), 14.0, Color(1.0, 0.72, 0.45), "Gumdrop Speedway"],
	"graveyard": [Vector3(-10, -16, -78), 11.0, Color(0.72, 0.7, 0.8), "Recipe Rest"],
	"fizz": [Vector3(-30, -10, 30), 8.0, Color(0.75, 1.0, 0.75), "Fizz Rock"],
	"picnic": [Vector3(30, -22, 40), 6.0, Color(0.8, 1.0, 0.7), "Picnic Crumb"],
	"jaw": [Vector3(-112, 6, -42), 7.0, Color(1.0, 0.85, 0.9), "Jawbreaker Rock"],
	"nap": [Vector3(-22, 44, 33), 5.0, Color(1.0, 0.8, 0.92), "Cloud Nine"],
}

## Licorice-rope bridges between islands.
const BRIDGES := [["plaza", "river"], ["river", "market"], ["river", "mast"], ["plaza", "fizz"], ["fizz", "heights"],
	["heights", "market"], ["plaza", "lab"], ["plaza", "speedway"], ["speedway", "graveyard"], ["river", "jaw"]]

const SHOP_POS := Vector3(-142.25, -12.6, 5.23)      # campaign.gd HUB_POS (the goals arrow points here)
const RELAY_POS := Vector3(-160, -9, -100)           # campaign.gd TOWERS "sky_city" (ray lands on the deck)
const PORTAL_POS := Vector3(0, 1.35, -7.14)          # portal_home.tscn TP4 (the way back down)
const GEYSER_POS := Vector3(-30, -10, 30)
const TELESCOPE_POS := Vector3(71, 2, 26)

## Licorice zip lines (candy_toys.gd): [foot of the top post, foot of the
## bottom post], city space, both on a deck.
const ZIP_PICNIC := [Vector3(13.9, -4, 15.4), Vector3(27.5, -22, 36.2)]     # Sprinkle Square -> Picnic Crumb
const ZIP_DECK := [Vector3(-17.8, 44, 32.4), Vector3(43.7, 2, 24.4)]        # Cloud Nine -> the Observation Deck

const SHOP_ITEMS := ["chihuahua_restitution for 100", "land_making_gun for 600", "weckingball for 1000", "laser_gun for 2000",
	"vtx_tier for 250", "antenna_tier for 400", "relay_beacon for 60", "spare_prop for 20", "emergency_battery for 40",
	"prop_repair for 0"]

# --- The researchers ----------------------------------------------------------------
## The Glonk: a second alien species. Small, polite, obsessed with field
## notes. They study other species' invasions (the hive below is their
## current thesis) and built their station out of the local cuisine.
## pos: city space, on a deck. job: "" or a JOBS id.
const FOLK := [
	{"id": "blip", "name": "Dr. Blip", "sub": "Head of Invasion Studies", "seed": 1, "pos": Vector3(7, -4, 3), "face": Vector3(0, -4, 0), "job": "survey",
		"lines": ["Welcome to Research Station Sucrose. Please do not lick the infrastructure.",
			"We are the Glonk. We do not invade. We take notes on those who do.",
			"The hive species below scores 3 out of 10 for invasion. No snacks, poor signage.",
			"Your craft is 9 centimetres across? Adorable. We have filed you under 'insects, loud'."]},
	{"id": "zib", "name": "Prof. Zibbet", "sub": "Comparative Abductions", "seed": 2, "pos": Vector3(60, 2, 28), "face": Vector3(52, 2, 20), "job": "quiz",
		"lines": ["I have a doctorate in cows. Ask me anything. Not that.",
			"The hive aliens took 400 years to find this planet. We found it by smell. Sugar.",
			"Peer review says my paper is 'delicious'. They ate it."]},
	{"id": "moop", "name": "Intern Moop", "sub": "Unpaid (in crystals)", "seed": 3, "pos": Vector3(-58, -8, -44), "face": Vector3(-50, -8, -36), "job": "samples",
		"lines": ["I was told this internship had 'sweet benefits'. It was a pun. It was only a pun.",
			"Do not tell Dr. Blip I fell in the river. Again.",
			"My thesis: 'Why Do Earth Drones Scream?' Early results: propellers."]},
	{"id": "quarka", "name": "Dr. Quarka", "sub": "Destructive Testing Lab", "seed": 4, "pos": Vector3(-124, -13, -12), "face": Vector3(-118, -13, -6), "job": "smash",
		"lines": ["Everything here is breakable. That is not a flaw. That is the experiment.",
			"We rebuild the city every four minutes. The frosting is load-bearing.",
			"Science is breaking things and writing it down. Otherwise it is just Tuesday."]},
	{"id": "nib", "name": "Nib", "sub": "Sprinkle Meteorologist", "seed": 5, "pos": Vector3(-62, 3, 30), "face": Vector3(-56, 3, 22), "job": "census",
		"lines": ["Forecast: sprinkles, then heavy sprinkles, clearing to sprinkles.",
			"A 40 percent chance of hundreds and thousands.",
			"I named every sprinkle once. Then it rained again.",
			"They say the Grand Gateau is hollow. Round the back, one panel is sugar glass. I did not tell you."]},
	{"id": "glorp", "name": "Glorp", "sub": "The Sweet Spot (shopkeeper)", "seed": 6, "pos": Vector3(-146.5, -13, 8.5), "face": Vector3(-142, -13, 5), "job": "",
		"lines": ["Parts, upgrades, and a cloak made of spun sugar. Land on the pad, small loud one.",
			"The Sugar-Coat Cloak: the hive scouts cannot see what they think is dessert.",
			"No refunds. No licking the display models."]},
	{"id": "fudd", "name": "Old Fudd", "sub": "Groundskeeper, Recipe Rest", "seed": 7, "pos": Vector3(-6, -16, -74), "face": Vector3(-10, -16, -80), "job": "",
		"lines": ["Here lie the recipes that did not make it. Mind the broccoli fudge. It is still angry.",
			"I bury them deep. The liver lollipops keep coming back up.",
			"Every tombstone is chocolate. Grief is 70 percent cocoa."]},
	{"id": "pip", "name": "Pip", "sub": "Race Marshal", "seed": 8, "pos": Vector3(44, -2, -56), "face": Vector3(40, -2, -62), "job": "",
		"lines": ["Fly up to a racer and press Interact to challenge it. Through the gumdrop hoops, in order.",
			"The gummy drones are fast. The lollipop probes are smug. Beat them both.",
			"Rule one of Gumdrop Speedway: do not eat the checkpoints."]},
	{"id": "dot", "name": "Dot", "sub": "Hive Watch, night shift", "seed": 9, "pos": Vector3(74, 2, 22), "face": Vector3(71, 2, 26), "job": "",
		"lines": ["I watch the hive through the telescope. Mostly they argue about parking.",
			"Day 212: the Mothership circled the valley again. Still cannot parallel park.",
			"Have a look yourself. Fly up to the eyepiece."]},
	{"id": "wim", "name": "Wim", "sub": "Bridge Inspector", "seed": 10, "pos": Vector3(-22, -4, -20), "face": Vector3(-30, -4, -28), "job": "",
		"lines": ["Licorice rope, wafer planks. Passed inspection. I ate the report.",
			"Please stop flying through the planks. They are structural. Emotionally.",
			"The bridges are perfectly safe for anyone who can fly."]},
]

# --- Research jobs (each pays once) ----------------------------------------------------
const JOBS := {
	"survey": {"title": "Field Survey", "pay": 120,
		"ask": "Field survey! Photograph four landmarks for my slideshow: hover close, look straight at each one and hold still.",
		"busy": "Keep snapping. %d of %d landmarks photographed.",
		"done": "Magnificent. Blurry, loud, and taken by an insect. Peer review will weep. Here: %d crystals.",
		"after": "Your photographs are on my fridge. All four of them. Mostly thumb.",
		"targets": [["Cocoa Falls", Vector3(-46, -14, -80)], ["the Candy-Cane Mast", Vector3(-168, 1, -104)],
			["the Great Jawbreaker", Vector3(-112, 8.2, -42)], ["the Hive Telescope", Vector3(71, 4.5, 26)]]},
	"quiz": {"title": "Pop Quiz", "pay": 100,
		"ask": "Pop quiz, small loud one! Fly through the gumdrop hoop with the right answer. Four questions.",
		"busy": "The quiz is running. Fly through an answer hoop.",
		"done": "Full marks! Well, eventually. You are now an honorary Glonk, second class. %d crystals.",
		"after": "No more questions. I am out of questions. I have only cows now.",
		"wrong": ["Incorrect! Bold, though.", "No. Science frowns. Try again.", "That is the answer a hive alien would give."],
		"questions": [
			["How do you pass a mini UFO's lunge?", ["Side-step it", "Out-run it forever", "Apologise"], 0],
			["What carries your video link underground?", ["Wishful thinking", "Relay beacons", "A very long cable"], 1],
			["What is this research station built from?", ["Regret", "Titanium", "Sweets"], 2],
			["What does the Sugar-Coat Cloak hide you from?", ["UFOs", "Chihuahuas", "Your battery bill"], 0]]},
	"samples": {"title": "Sample Run", "pay": 150,
		"ask": "I need three samples before Dr. Blip notices: fly through each floating jar and bring it back to me. They melt in 75 seconds!",
		"busy": "%d of %d samples delivered. Next: %s.",
		"done": "All three! And none of them in the river. You are a better intern than me. %d crystals.",
		"after": "I labelled the samples 'A', 'B' and 'delicious'.",
		"samples": [["hot chocolate from the falls", Vector3(-50, -6.5, -74)], ["fizz from the geyser", Vector3(-30, -3, 30)],
			["frosting from the tallest cake", Vector3(-70, 19.5, 42)]]},
	"smash": {"title": "Destructive Testing", "pay": 80, "count": 30,
		"ask": "Destructive testing! Break thirty things. Anything. Fences, lollipops, windows. For science. I will count.",
		"busy": "%d of %d things destroyed. The data is beautiful.",
		"done": "Thirty! Sample size achieved. Conclusion: candy breaks. Groundbreaking. %d crystals.",
		"after": "Further destruction is unfunded but encouraged."},
	"census": {"title": "Sprinkle Census", "pay": 130,
		"ask": "My six weather probes need reading. They float around the city: hover right next to each one for a moment.",
		"busy": "%d of %d probes read. The sprinkles are restless.",
		"done": "Six readings! Forecast confirmed: sprinkles. %d crystals, and my eternal low-pressure gratitude.",
		"after": "Tomorrow: sprinkles. I checked.",
		"probes": [Vector3(20, 6, -34), Vector3(-34, -16, -40), Vector3(-104, 2, 20), Vector3(-150, -2, -64),
			Vector3(26, -14, 12), Vector3(-72, 26, 42)]},
}

# --- Rival candy drones (features/hoops tech: hoops crossed in order) ------------------
## Hoop centres, city space. Races list indices into this.
const HOOPS := [
	Vector3(34, 2, -62), Vector3(14, 0, -44), Vector3(-14, -6, -50), Vector3(-36, -3, -72),      # 0-3
	Vector3(-62, 2, -86), Vector3(-96, 0, -76), Vector3(-126, -4, -88), Vector3(-152, 0, -76),  # 4-7
	Vector3(-156, -6, -40), Vector3(-158, -6, 22), Vector3(-116, -4, 38), Vector3(-90, 12, 34), # 8-11
	Vector3(-52, 9, 22), Vector3(-32, 0, 6), Vector3(-6, 2, 30), Vector3(30, 5, 26),           # 12-15
	Vector3(58, 11, 0), Vector3(62, 3, -36),                                                    # 16-17
	Vector3(-36, -2, -22), Vector3(-104, -6, -28), Vector3(0, -22, -6), Vector3(-44, -20, -84), # 18-21 (shortcuts, under the plaza, under the falls)
]
const HOOP_RADIUS := 2.2

## pace: the rival's speed (m/s) along the course. reward: first win.
const RIVALS := [
	{"id": "gus", "name": "Gummi Gus", "kind": "gummy", "color": Color(0.35, 0.85, 0.4), "pace": 4.6, "reward": 60,
		"course": [0, 1, 2, 18, 13, 14, 15, 16, 17, 0], "title": "Plaza Lap",
		"hello": "Oh. A race? I suppose. I was mostly napping. Around the square, through the hoops.",
		"taunts": ["No rush...", "I am pacing myself.", "Is it nap time yet?"],
		"win": "You win. Good. I can go back to sleep.", "lose": "I won? I did not mean to. Sorry."},
	{"id": "probe7", "name": "Lolli Probe 7", "kind": "lolli", "color": Color(1.0, 0.45, 0.75), "pace": 6.2, "reward": 120,
		"course": [0, 1, 2, 3, 4, 5, 6, 7, 8, 19, 18, 1, 0], "title": "Peppermint Run",
		"hello": "Unit 7 accepts. Course: Cocoa Falls, Peppermint Point and back. Your odds: 31.4 percent. Rounded up.",
		"taunts": ["Your line through that hoop was suboptimal.", "Recalculating your odds. Downward.", "Probe 7 is ahead. As predicted."],
		"win": "Result logged: organic pilot wins. Filing a complaint with mathematics.", "lose": "As calculated. Probe 7 thanks you for the data."},
	{"id": "sour", "name": "Sour Patch", "kind": "gummy", "color": Color(1.0, 0.85, 0.15), "pace": 7.8, "reward": 200,
		"course": [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 0], "title": "Grand Sucrose Circuit",
		"hello": "You? Race ME? Ha! The whole city, every hoop. Try not to cry on the frosting.",
		"taunts": ["Eat my sugar dust!", "Is that thing even switched on?", "My grandmother flies faster. She is a marshmallow."],
		"win": "WHAT. No. Rematch. I had a sprinkle in my rotor.", "lose": "Sour for you, sweet for me. Ha!"},
	{"id": "fizz", "name": "Professor Fizz", "kind": "lolli", "color": Color(0.45, 0.75, 1.0), "pace": 9.4, "reward": 350,
		"course": [0, 17, 16, 15, 14, 20, 13, 12, 11, 10, 9, 8, 7, 6, 5, 4, 21, 3, 2, 1, 0], "title": "The Fizz Reversal",
		"hello": "Ah, a challenger. My course runs the circuit backwards, under the square and beneath the falls. Do keep up.",
		"taunts": ["Carbonation is ninety percent confidence.", "Observe the racing line. Take notes.", "I am barely fizzing."],
		"win": "Remarkable! You have out-fizzed the Professor. I shall publish this. Under your name. Mostly.", "lose": "Class dismissed."},
]

# --- Easter eggs (one-off finds) -----------------------------------------------------
## kind "near": found by flying within `r` of `pos`. Others are triggered by
## their own code (candy_eggs.gd). pay: crystals, once.
const EGGS := {
	"picnic": {"name": "The Gummy Bear Picnic", "pos": Vector3(30, -21.5, 40), "r": 4.0, "pay": 20,
		"text": "A gummy bear picnic. They were having such a nice day."},
	"jawbreaker": {"name": "The Great Jawbreaker", "pay": 250, "kind": "custom",
		"text": "50 hits! The Great Jawbreaker cracks open."},
	"cake_room": {"name": "The Room Inside the Cake", "pos": Vector3(-70, 5.5, 42), "r": 2.4, "pay": 40,
		"text": "A secret disco inside the cake. Membership: you."},
	"diary": {"name": "The Field Diary", "pos": Vector3(55.5, 3.2, 14.5), "r": 1.6, "pay": 15, "kind": "diary",
		"text": "An alien's field diary of Earth observations."},
	"fountain": {"name": "Behind the Chocolate Fountain", "pos": Vector3(-86, -6.6, -70), "r": 2.4, "pay": 40, "kind": "ring",
		"text": "Behind the chocolate curtain. Sticky, but private."},
	"graveyard": {"name": "Recipe Rest", "pos": Vector3(-10, -15, -78), "r": 6.0, "pay": 15,
		"text": "The candy graveyard of failed recipes. Pay your respects."},
	"button": {"name": "The Button", "pay": 10, "kind": "custom",
		"text": "It said DO NOT PRESS. Sprinkle storm!"},
	"gum": {"name": "Under the Table", "pos": Vector3(0, -22.5, -6), "r": 4.5, "pay": 25,
		"text": "Chewed gum under Sprinkle Square. Somebody signed it: 'Blip woz ere'."},
	"telescope": {"name": "Hive Watch", "pos": Vector3(69.2, 5.4, 23.6), "r": 1.3, "pay": 15,
		"text": "Through the telescope: the hive, 500 m down. Two saucers are fighting over one parking space."},
	"model": {"name": "The City in Miniature", "pos": Vector3(-126, -11.7, 8.5), "r": 1.5, "pay": 15,
		"text": "A tiny candy model of the candy city. There is a tinier you on it."},
	"nap": {"name": "Cloud Nine", "pos": Vector3(-22, 45, 33), "r": 4.5, "pay": 30,
		"text": "An intern asleep on a cloud, filed under 'field work'. Ride the geyser to get here."},
	"donut": {"name": "Hole in One", "pos": Vector3(18, 14, 44), "r": 1.1, "pay": 30,
		"text": "Straight through the giant donut. Hole in one!"},
	"fanart": {"name": "Fan Art", "pos": Vector3(41, -0.6, -70), "r": 1.6, "pay": 15,
		"text": "A marzipan statue of... you? The plaque says 'Insect, Loud (life size x 20)'."},
	"golden": {"name": "The Golden Gumball", "pay": 40, "kind": "custom",
		"text": "The one golden gumball in the machine. Yours now."},
	"bottle": {"name": "Message in a Bottle", "pos": Vector3(-44, -52, -85), "r": 3.0, "pay": 40,
		"text": "A bottle at the foot of the falls: 'Send help. Or more chocolate. Mostly chocolate.'"},
	"cherry": {"name": "The Cherry on Top", "pay": 20, "kind": "custom",
		"text": "You popped the cherry on the tallest cake. The mayor will hear of this."},
	"cow": {"name": "Specimen: Moo", "pos": Vector3(51, 3.4, 30), "r": 1.6, "pay": 15,
		"text": "A plush cow in a specimen jar. Label: 'Recovered from hive. Do not return.'"},
	"moon": {"name": "Sugar High", "pos": Vector3(-30, 78, 30), "r": 6.0, "pay": 30,
		"text": "Higher than the clouds. That is a cookie moon, and somebody took a bite."},
	# --- Toys (candy_toys.gd). All "custom": their own code finds them.
	"gong": {"name": "Dinner Is Served", "pay": 12, "kind": "custom",
		"text": "You rang the dinner gong on Peppermint Point. Every Glonk in the city ducked."},
	"chute": {"name": "The Great Gumball Run", "pay": 12, "kind": "custom",
		"text": "Six gumballs, two and three quarter turns, one satisfying pop."},
	"seesaw": {"name": "Low Orbit", "pay": 12, "kind": "custom",
		"text": "You landed on the see-saw. The gummy bear on the other end has left the island."},
	"pinwheels": {"name": "Wind Farm", "pay": 15, "kind": "custom",
		"text": "Every pinwheel on the Observation Deck spinning at once. Nib's forecast: breezy, locally."},
	"floss": {"name": "Cloud Maker", "pay": 12, "kind": "custom",
		"text": "The Floss-O-Matic spun you a cloud. Fly through it. It is delicious."},
	"zipline": {"name": "The Licorice Line", "pay": 15, "kind": "custom",
		"text": "You rode a licorice zip line all the way down."},
	"trampoline": {"name": "Boing", "pay": 12, "kind": "custom",
		"text": "Three bounces in a row on the marshmallow. A personal best for an insect."},
	"grotto": {"name": "The Sugar Geode", "pay": 30, "kind": "custom",
		"text": "A hanging geode of rock candy under Gingerbread Row, and a hermit who wanted some quiet."},
	"crypt": {"name": "The Original Recipe", "pay": 25, "kind": "custom",
		"text": "The lever behind the tombstone opens the crypt. The Original Recipe: sugar, more sugar, see step one."},
	"organ": {"name": "Soda Organ Recital", "pay": 15, "kind": "custom",
		"text": "All eight bottles of the soda organ in one pass. Nearly a tune."},
	"bubbles": {"name": "Pop Star", "pay": 12, "kind": "custom",
		"text": "Ten bubblegum bubbles popped. Your rotors are sticky now."},
	"dance": {"name": "Disco Insecto", "pay": 15, "kind": "custom",
		"text": "All nine tiles of the dance floor lit at once."},
	"jelly": {"name": "It Wobbles", "pay": 8, "kind": "custom",
		"text": "You poked the jelly on Picnic Crumb. It will wobble for some time."},
	# --- One secret per house (candy_homes.gd).
	"h_nap": {"name": "Sleep Talker", "pay": 8, "kind": "custom", "text": "A Glonk asleep at home, mumbling about peer review."},
	"h_earth": {"name": "Earth Samples", "pay": 8, "kind": "custom", "text": "A fridge of Earth samples: kale, tap water and one left sock."},
	"h_wafer_wall": {"name": "Nothing Behind This Wall", "pay": 10, "kind": "custom", "text": "The hoard behind the wafer wall that said there was nothing behind it."},
	"h_aquarium": {"name": "Do Not Tap the Glass", "pay": 8, "kind": "custom", "text": "You tapped the glass. The gummy fish are free."},
	"h_bakery": {"name": "Fresh Batch", "pay": 8, "kind": "custom", "text": "You rang the oven bell at the bakery. Ding."},
	"h_music": {"name": "Sweet Music", "pay": 8, "kind": "custom", "text": "Every bar of the rock-candy xylophone, played by a drone."},
	"h_gym": {"name": "Float Like a Gumdrop", "pay": 8, "kind": "custom", "text": "Three rounds with the punching bag at the Glonk gym."},
	"h_greenhouse": {"name": "Green Rotors", "pay": 8, "kind": "custom", "text": "Your downwash watered the sprout. It is a jelly beanstalk now."},
	"h_laundry": {"name": "Spin Cycle", "pay": 8, "kind": "custom", "text": "You started the washing machine. One sock is missing. It is in the fridge."},
	"h_arcade": {"name": "High Score", "pay": 8, "kind": "custom", "text": "New high score on Hive Invaders: INSECT, LOUD 999999."},
	"h_post": {"name": "Ring Once", "pay": 8, "kind": "custom", "text": "You rang the post office bell three times. The sign said once."},
	"h_fortune": {"name": "Madame Gloop Sees All", "pay": 8, "kind": "custom", "text": "The crystal ball told your fortune. It was mostly about crashing."},
	"h_bath": {"name": "Rubber Duck", "pay": 8, "kind": "custom", "text": "You squeaked the rubber duck in the bath house."},
	"h_trophy": {"name": "Participation", "pay": 8, "kind": "custom", "text": "You broke Gummi Gus's participation trophy. It was his only one."},
	"h_clock": {"name": "Cuckoo. Sorry: Glonk", "pay": 8, "kind": "custom", "text": "You knocked on the cuckoo clock and something answered."},
	"h_gallery": {"name": "Feng Shui", "pay": 8, "kind": "custom", "text": "You straightened the crooked painting in the gallery."},
	"h_dentist": {"name": "Open Wide", "pay": 8, "kind": "custom", "text": "The city's dentist. Nobody here has teeth. Appointments ever: 0."},
	"h_pantry": {"name": "Not Cookies", "pay": 8, "kind": "custom", "text": "The jar marked NOT COOKIES was full of cookies."},
	"h_chess": {"name": "Checkmate, Sort Of", "pay": 8, "kind": "custom", "text": "You took the king with a drone. Nobody knew the rules anyway."},
	"h_beans": {"name": "The Odd Bean Out", "pay": 10, "kind": "custom", "text": "The one liquorice bean in the counting room. The count was wrong all along."},
	"h_choclab": {"name": "Unstable Fudge", "pay": 10, "kind": "custom", "text": "Mint, pink and lemon, all at once. The chocolate lab needs repainting."},
	"h_vault": {"name": "The Gobstopper Vault", "pay": 25, "kind": "custom", "text": "Mint, lemon, cherry: the vault combination, as written down in the Relay Hut."},
	"h_taffy": {"name": "Jammed It", "pay": 10, "kind": "custom", "text": "You jammed the taffy-pulling machine. For science."},
	"h_sherbet": {"name": "Dip Dab", "pay": 8, "kind": "custom", "text": "Straight through the sherbet tub. You fizz."},
	"h_library": {"name": "The Reading Nook", "pay": 20, "kind": "custom", "text": "The red book opens the bookcase. Behind it: a cushion, a lamp and a banned cookbook."},
	"h_mint": {"name": "No Longer Mint", "pay": 8, "kind": "custom", "text": "Condition: was mint. You break it, you bought it."},
	"h_travel": {"name": "You Are Here, Roughly", "pay": 8, "kind": "custom", "text": "You spun the globe at Bon Bon Voyage."},
	"h_radio": {"name": "Glonk FM", "pay": 8, "kind": "custom", "text": "You retuned the radio in the Relay Hut. All whale song, all the time."},
	"h_valley": {"name": "The Valley in Miniature", "pay": 10, "kind": "custom", "text": "The Department's model of the valley below. You are not on it."},
	"h_teaparty": {"name": "A Seat at the Table", "pay": 10, "kind": "custom", "text": "The gummy bears' tea party inside the Grand Gateau. They saved you a seat."},
	"h_mayor": {"name": "The Mayor Is Out", "pay": 8, "kind": "custom", "text": "The mayor's office at the top of the Grand Gateau. The mayor is the cherry."},
	"h_stockroom": {"name": "No Licking", "pay": 8, "kind": "custom", "text": "You bumped the display model in Glorp's stock room. That counts as licking."},
}

const DIARY := [
	"Day 1. The humans keep small wolves as servants. The wolves do no work. Unclear who serves whom.",
	"Day 4. Humans stare at glowing rectangles for hours. We suspect the rectangles are in charge.",
	"Day 9. A 'chihuahua' is not a cow. Noted, after the incident.",
	"Day 15. Earth cows remain the most intelligent species. They have not built a single weapon.",
	"Day 23. The local 'drone' is 9 cm wide and extremely angry. Classification: bee, artificial.",
	"Day 31. Humans voluntarily eat a food called 'kale'. No invasion necessary. They are already suffering.",
	"Day 40. The hive aliens invaded a planet with no parking. Amateurs.",
	"Day 52. Built the station from sweets. Regret: seagulls. Earth has seagulls.",
]

const EPITAPHS := ["BROCCOLI FUDGE\n'Why.'", "LIVER LOLLIPOP\ngone, not missed", "GARLIC GUMDROPS\nloved by no one", "TUNA TAFFY\n2 days old. smelled 40.",
	"SPINACH SHERBET\nrest in peas", "MUSTARD MARSHMALLOW\nit was yellow, at least", "PICKLE POPS\nbriefly popular\nwith one intern",
	"ANCHOVY ECLAIR\nwe do not speak of it", "SOAP CARAMEL\nan honest mistake", "HOT SAUCE NOUGAT\nMoop is still crying"]

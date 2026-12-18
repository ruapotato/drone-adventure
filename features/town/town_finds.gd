extends RefCounted
## Treasure and secrets that exist only inside Sutherlin's houses and shops.
##
## Stashes: about a third of the houses and most shops hold one small
## treasure in a believable spot (a crystal jar on a shelf, a coin tin under
## the bed or the stairs, a wall safe behind a picture you have to break, a
## box in the attic, the till). Which house has what is decided by its lot
## id alone (house_stash / shop_stash). One-time, modest (4 to 20 crystals:
## docs/ECONOMY.md's anti-farm rule), saved as two bitsets.
##
## One-offs: ONEOFFS, hand-authored secrets each built into ONE house or
## shop (by lot id or by the shop's sign). Found by flying up to them, or
## by what the entry says (fly the loop, hover, thread the gates...);
## toasted, paid once (ONEOFF_REWARD) and saved by id.
##
## Saved in drone.inventory["town_finds"]: {"v": 1, "h": hex bitset over
## town_layout LOTS (stash taken), "s": hex bitset over the shop units,
## "one": [one-off ids], "sets": [finished SETS keys]}.
##
## Static, worker-thread safe: town.gd's interior worker calls build_oneoff
## and draws the stash spots; the manager half lives in town.gd.

const RK = preload("res://features/town/room_kit.gd")
const XB = preload("res://features/town/xb.gd")
const Builder = preload("res://features/indoor/builder.gd")
const Breakable = preload("res://features/wanted/breakable.gd")
const ANIM_PATH := "res://features/town/find_anim.gd"
const MORE_PATH := "res://features/town/town_finds_in.gd"

const SAVE_KEY := "town_finds"
const HOUSE_PCT := 36              # houses with a stash
const SHOP_PCT := 62               # shop units with a stash
const STASH_VALUES := [4, 5, 6, 8, 10, 12, 15]
const ONEOFF_REWARD := 30

const STASH_TEXT := {"jar": "a crystal jar up on the shelf", "bed": "a coin tin under the bed", "stairs": "a coin tin under the stairs",
	"safe": "a wall safe behind the picture", "attic": "a dusty box in the attic", "corner": "a coin tin in the corner",
	"till": "the lucky crystal in the till", "backroom": "a forgotten box on the top shelf"}

## at: a lot id (town_layout LOTS), "shop:<sign>" or "out" (outdoors, at
## "where": see town_odd.gd). name: the toast's title. text: what the pilot
## sees. hint: shown once on coming near, for the ones that want something
## done. This list is the single source: features/replay counts its ids.
const ONEOFFS := [
	{"id": "train_set", "at": "h593", "name": "The Sutherlin & Umpqua Line", "text": "All aboard! The 4:15 to the sofa is running again.",
		"hint": "A model railway. Fly a lap round the track and see what happens."},
	{"id": "conspiracy_wall", "at": "h913", "name": "The Wall", "text": "Red string, cow photos and one word: GLONK. Somebody has been paying attention."},
	{"id": "bookcase_room", "at": "h204", "name": "The Room Behind the Bookcase", "text": "One book is missing, and there is a room behind the gap.",
		"hint": "That bookcase is deeper than the wall. One book is missing..."},
	{"id": "jackalope", "at": "h145", "name": "The Jackalope", "text": "Lepus cornutus, shot (it says) in 1962. The plaque spells 'genuine' wrong."},
	{"id": "tomato_closet", "at": "h494", "name": "The 'Tomato' Closet", "text": "Grow lights, foil, a fan. They really are tomatoes. Prize-winning ones."},
	{"id": "wrong_clocks", "at": "h820", "name": "The Wall of Clocks", "text": "Twenty-three clocks, twenty-three opinions. One is running backwards."},
	{"id": "glonk_radio", "at": "h352", "name": "Forty Metres, After Dark", "text": "kzzt... 'glonk. glonk? GLONK.' The Glonk are on the ham bands tonight.",
		"hint": "The radio is on. Hover by the speaker and listen."},
	{"id": "blanket_fort", "at": "a3", "name": "Fort NO DRONES", "text": "You are in direct violation of the sign. Worth it: there are snacks."},
	{"id": "fridge_cat", "at": "h101", "name": "Chairman Meow", "text": "SWAT! The cat on the fridge has been waiting all day for exactly this.",
		"hint": "There is a cat on the fridge. It is watching you very closely."},
	{"id": "bowling_shrine", "at": "h402", "name": "The Shrine of the Perfect Game", "text": "300, on 14 March 1987. The ball has not been touched since."},
	{"id": "gnome_council", "at": "h155", "name": "The Gnome Council", "text": "The council is in session. The motion to ban drones passes 7 to 0."},
	{"id": "disco_den", "at": "h882", "name": "Studio 541", "text": "A mirror ball, a light-up floor and nobody home. The party never left."},
	{"id": "bigfoot_casts", "at": "h226", "name": "The Evidence Room", "text": "Plaster casts, blurry photos and a size 22 costume. 'Research purposes.'"},
	{"id": "rubber_ducks", "at": "h79", "name": "The Duck Bath", "text": "One bathtub. Four hundred rubber ducks. They are all facing you."},
	{"id": "tiny_town", "at": "h479", "name": "Sutherlin, 1:87", "text": "The whole of Main Street on a table, with a tiny drone on a wire. It is you."},
	{"id": "whoop_track", "at": "h322", "name": "The Rival's Living-Room Track", "text": "Three gates, clean. Somebody in this house flies, and now they know you do.",
		"hint": "Three whoop gates set up indoors. Thread all three."},
	{"id": "velvet_king", "at": "h568", "name": "The King, on Velvet", "text": "A black velvet painting, two candles and a pair of blue suede shoes."},
	{"id": "pickle_wall", "at": "h666", "name": "The Pickle Archive", "text": "Dill, 1987 to today, in order. Do NOT break the 1987."},
	{"id": "sock_museum", "at": "h366", "name": "The Museum of Lost Socks", "text": "Every sock the dryer ever gave back, framed. Admission by donation (one sock)."},
	{"id": "upside_down", "at": "h478", "name": "The Upside-Down Room", "text": "The furniture is on the ceiling. Nobody will say why."},
	{"id": "hamster_castle", "at": "h243", "name": "Castle Nibbles", "text": "Four towers, a drawbridge and a wheel. His Majesty is doing his laps."},
	{"id": "glonk_egg", "at": "h804", "name": "The Egg in the Shoebox", "text": "It glows, it hums and somebody knitted it a hat."},
	{"id": "pizza_tower", "at": "h90", "name": "The Leaning Tower of Pizza", "text": "Sixty-one boxes and a flag. An architectural wonder of Sutherlin."},
	{"id": "squirrel_poker", "at": "h646", "name": "Squirrels Playing Poker", "text": "Taxidermy. The one on the left is clearly bluffing."},
	{"id": "ukulele_wall", "at": "h423", "name": "Ninety-Nine Ukuleles", "text": "And not one of them in tune."},
	{"id": "doll_audience", "at": "h365", "name": "The Audience", "text": "Forty porcelain dolls. They were all facing the window a second ago."},
	{"id": "aquarium_wall", "at": "h483", "name": "The Living Room Reef", "text": "A wall of glowing water, one tiny diver, one very smug goldfish."},
	{"id": "time_capsule", "at": "h799", "name": "DO NOT OPEN UNTIL 2046", "text": "A time capsule, taped shut, with a crayon drawing of a drone on the lid."},
	{"id": "moon_room", "at": "h240", "name": "Tranquility Base", "text": "Craters on the floor, stars on the walls and a lander made of kitchen foil."},
	{"id": "the_still", "at": "h273", "name": "Grandpa's Science Project", "text": "Copper, coils and jars marked XXX. 'It is for the lawnmower.'"},
	{"id": "brick_city", "at": "h348", "name": "Brickopolis", "text": "A city of ten thousand bricks, and one dinosaur with plans for it."},
	{"id": "sourdough", "at": "h193", "name": "Gerald", "text": "The sourdough starter got out of its jar in 2019. It has a name and, now, eyes."},
	# --- shops
	{"id": "bank_vault", "at": "shop:Banner Bank", "name": "The Vault Was Open", "text": "Deposit boxes floor to ceiling, and somebody left the big door ajar.",
		"hint": "The vault door is ajar..."},
	{"id": "pen_chain", "at": "shop:Umpqua Bank", "name": "The Pen on the Chain", "text": "Forty metres of chain, so that nobody steals the pen. The pen is gone."},
	{"id": "toy_robot", "at": "shop:Tim's Treehouse", "name": "Sir Clanksalot", "text": "A two-metre tin robot. His head follows you round the shop."},
	{"id": "champion_poodle", "at": "shop:Sutherlin Pets Grooming", "name": "Best in Show", "text": "Six pompoms, four rosettes, zero dignity. Her name is Duchess Fluffington."},
	{"id": "navigator_burger", "at": "shop:GPS Grill", "name": "The Navigator", "text": "Nine patties tall. Finish it and your photo goes on the wall. The wall is empty."},
	{"id": "tire_throne", "at": "shop:Les Schwab Tire Center", "name": "The Tire Throne", "text": "All-season radials and a hubcap crown. Long may you roll."},
	{"id": "chick_brooder", "at": "shop:Central Feed & Supply", "name": "Peep Show", "text": "A dozen chicks under a red lamp, all peeping at once at the big loud bird."},
	{"id": "ship_bottle", "at": "shop:Pirate Glass", "name": "The Ship in the Bottle", "text": "A bottle the size of a canoe, a galleon inside it, and a chest that glows."},
	{"id": "mech_heifer", "at": "shop:The Salty Heifer", "name": "The Mechanical Heifer", "text": "Eight seconds is the record. She bucks whenever something small flies past.",
		"hint": "Is that a rodeo machine?"},
	{"id": "eternal_hotdog", "at": "shop:Shell", "name": "The Eternal Hot Dog", "text": "It has been turning on that roller since 1997. It is load-bearing now."},
	{"id": "domino_run", "at": "shop:Domino's", "name": "The Other Dominoes", "text": "Somebody set up three hundred real ones behind the counter. Do. Not. Sneeze."},
	{"id": "almost_fixed", "at": "shop:NAPA Auto Parts", "name": "Almost Fixed", "text": "An engine on a stand since 1998, and a tray of the bolts that were left over."},
	{"id": "two_dollar", "at": "shop:Dollar General", "name": "The Two-Dollar Item", "text": "Under a spotlight, behind a rope: the one thing in the shop that costs two dollars."},
	{"id": "lost_found", "at": "shop:Sutherlin School District 130", "name": "Lost and Found Mountain", "text": "Forty years of single mittens, and on the summit a confiscated drone."},
	{"id": "lamp_unit", "at": "shop:Busy B Mini Storage", "name": "Unit 7", "text": "The door is up. Inside: nothing but lamps, all of them on."},
	{"id": "claims_wall", "at": "shop:Farmers Insurance", "name": "The Wall of Claims", "text": "Claim 4471: 'tiny helicopter versus wedding cake'. You know nothing about that."},
	{"id": "big_ear", "at": "shop:Hearing Aid Center", "name": "The Big Ear", "text": "A two-metre ear. Fly close and whisper something nice."},
	{"id": "backpack_king", "at": "shop:Backpack King", "name": "His Majesty", "text": "The King himself: one mannequin, a crown and fourteen backpacks."},
	{"id": "sombrero_lobster", "at": "shop:Cancun Mexican & Seafood", "name": "Don Pinza", "text": "The lobster in the tank wears a tiny sombrero and answers to nobody."},
	# --- second batch: outdoors (town_odd.gd), more houses and shops (town_finds_in.gd).
	# "r": reward, "set": SETS key, "after": an id (or "set:<key>") that must be found first,
	# "when": "night" | "rain", "hard": no sparkle, a hint instead, "pc": a computer flag (see marv_tin).
	{"id": "gnome_fishing", "at": "out", "where": ["yard", "h926", 0.5, 0.45], "name": "The Gnome Who Went Fishing", "text": "In a bird bath. He says they are biting.", "r": 12, "set": "gnomes"},
	{"id": "gnome_roof", "at": "out", "where": ["roof", "h858", 0.2], "name": "The Gnome on the Ridge", "text": "A telescope, a roof and a lifelong dream of being taller.", "r": 12, "set": "gnomes"},
	{"id": "gnome_hitchhiker", "at": "out", "where": ["front", "h656", 0.15, 0.25], "name": "The Hitch-Hiking Gnome", "text": "'PORTLAND (or anywhere)'. He has been waiting since spring.", "r": 12, "set": "gnomes"},
	{"id": "gnome_trucker", "at": "out", "where": ["yard", "h387", 0.5, 0.45], "name": "The Gnome in the Dump Truck", "text": "Stolen, technically. He left a note and a button.", "r": 12, "set": "gnomes"},
	{"id": "gnome_shoproof", "at": "out", "where": ["boxroof", "box_1117031771", 0, 0], "name": "The Sunbathing Gnome", "text": "A deck chair, a lemonade and the whole roof to himself.", "r": 12, "set": "gnomes"},
	{"id": "gnome_playground", "at": "out", "where": ["civicg", "playground", 0.75, 11.9, 180], "name": "The Gnome in the Queue", "text": "Waiting politely for the slide. There is nobody else in the queue.", "r": 12, "set": "gnomes"},
	{"id": "gnome_church", "at": "out", "where": ["civicg", "church", 2.5, 14.3, 0], "name": "The Gnome With the Suitcase", "text": "Sunday best, tiny umbrella. Running away to join a nicer garden.", "r": 12, "set": "gnomes"},
	{"id": "gnome_umpire", "at": "out", "where": ["civicg", "park", 0.0, -1.6, 0], "name": "The Umpire", "text": "Black coat, chest pad, and he has already made up his mind. YER OUT.", "r": 12, "set": "gnomes"},
	{"id": "cat_marmalade", "at": "out", "where": ["roof", "h780", 0.25], "name": "Marmalade", "text": "Marmalade is on the roof again and will come down when Marmalade feels like it.", "r": 12, "set": "cats"},
	{"id": "cat_tux", "at": "out", "where": ["roof", "h461", -0.3], "name": "Mr. Tuxedo", "text": "Formally dressed, on a ridge, judging the whole street.", "r": 12, "set": "cats"},
	{"id": "cat_smoke", "at": "out", "where": ["roof", "h987", 0.25], "name": "Smoke", "text": "Asleep in the one warm spot on the roof. Opens one eye. Closes it.", "r": 12, "set": "cats"},
	{"id": "cat_snowball", "at": "out", "where": ["roof", "h205", -0.3], "name": "Snowball", "text": "White cat, dark roof. Not as hidden as she thinks.", "r": 12, "set": "cats"},
	{"id": "cat_calico", "at": "out", "where": ["roof", "h632", 0.25], "name": "Patches", "text": "Up here since Tuesday, out of pure stubbornness.", "r": 12, "set": "cats"},
	{"id": "cat_void", "at": "out", "where": ["roof", "h61", -0.25], "name": "The Void", "text": "A cat-shaped hole in the roof, with two green eyes in it.", "r": 12, "set": "cats"},
	{"id": "rock_ladybug", "at": "out", "where": ["front", "h771", 0.85, 0.15], "name": "The Ladybug Rock", "text": "Somebody painted a rock and left it for somebody. That is you.", "r": 12, "set": "rocks"},
	{"id": "rock_kind", "at": "out", "where": ["civic", "school", 9.38, 0.2, 10.35, 0], "name": "The 'Be Kind' Rock", "text": "BE KIND. (also: land softly)", "r": 12, "set": "rocks"},
	{"id": "rock_rainbow", "at": "out", "where": ["civicg", "shelter", -5.4, 2.0, 0], "name": "The Rainbow Rock", "text": "Six stripes, slightly wonky. A masterpiece.", "r": 12, "set": "rocks"},
	{"id": "rock_rock", "at": "out", "where": ["yard", "h382", 0.3, 0.8], "name": "The Rock Painted as a Rock", "text": "A rock, carefully painted to look like a slightly smaller rock.", "r": 12, "set": "rocks"},
	{"id": "rock_drone", "at": "out", "where": ["civicg", "fire", -7.6, 4.0, 0], "name": "The Drone Rock", "text": "A painted whoop with four orange props. You have a fan in this town.", "r": 12, "set": "rocks"},
	{"id": "vane_rooster", "at": "out", "where": ["roof", "h1006", -0.3], "name": "The Rooster Weathervane", "text": "PING! Round and round he goes. North is wherever he says it is.", "r": 15, "set": "vanes",
		"hint": "A weathervane. It looks like it would spin if something small hit it."},
	{"id": "vane_whale", "at": "out", "where": ["roof", "h740", -0.3], "name": "The Whale Weathervane", "text": "PING! Thar she blows, in every direction at once.", "r": 15, "set": "vanes",
		"hint": "A weathervane. It looks like it would spin if something small hit it."},
	{"id": "vane_pig", "at": "out", "where": ["roof", "h767", -0.3], "name": "The Flying Pig Weathervane", "text": "PING! Pigs do fly, clockwise.", "r": 15, "set": "vanes",
		"hint": "A weathervane. It looks like it would spin if something small hit it."},
	{"id": "balloon_red", "at": "out", "where": ["tree", "h957"], "name": "Happy Birthday, Somebody", "text": "A red balloon in a treetop. The party was three streets away.", "r": 12, "set": "balloons"},
	{"id": "balloon_foil", "at": "out", "where": ["tree", "h594"], "name": "Congrats, Grad", "text": "Still shiny, still up a tree, class of whenever.", "r": 12, "set": "balloons"},
	{"id": "balloon_unicorn", "at": "out", "where": ["tree", "h681"], "name": "The Unicorn", "text": "A unicorn balloon, loose since the fair, living its best life.", "r": 12, "set": "balloons"},
	{"id": "balloon_get_well", "at": "out", "where": ["tree", "h255"], "name": "Get Well Soon", "text": "It got away at the door. They got well anyway.", "r": 12, "set": "balloons"},
	# The end of a treasure hunt that starts on the town's computers (features/pc/os/eggs.gd):
	# "pc": a flag the computers set in the save (drone.inventory["pc"].flags); until then the
	# tin is not there at all.
	{"id": "marv_tin", "at": "out", "where": ["civic", "shelter", 2.4, 3.98, 0.0, 0], "name": "Tape 117", "text": "Marv's biscuit tin, taped shut since 1991. Inside: one cassette, labelled 'THE ONE WHERE IT ANSWERS'. And his savings, in crystals.", "r": 40, "hard": true, "pc": "tapes"},
	{"id": "stork_nest", "at": "out", "where": ["chim", "h651"], "name": "The Stork on the Chimney", "text": "A nest, a stork and a bundle. Somebody on this street is getting news.", "r": 12},
	{"id": "santa_legs", "at": "out", "where": ["chim", "h3"], "name": "Stuck Since December", "text": "Two boots and a sack. He says he is fine and to come back in eleven months.", "r": 12},
	{"id": "frisbee_roof", "at": "out", "where": ["roof", "h410", 0.0], "name": "The Frisbee Graveyard", "text": "Seven frisbees, a boomerang and one ice-cream tub lid. Nothing comes back from this roof.", "r": 12},
	{"id": "stargazer", "at": "out", "where": ["roof", "h147", 0.1], "name": "The Stargazer's Perch", "text": "Saturn, a thermos and a deck chair on the ridge. Best seat in Sutherlin.", "r": 35, "when": "night", "hard": true,
		"hint": "A deck chair and a telescope on a roof. Nobody stargazes by day: come back after dark and take the seat."},
	{"id": "wok_dish", "at": "out", "where": ["roof", "h225", 0.0], "name": "PHONE HOME", "text": "A satellite dish made from a wok and a coat hanger. It gets four channels and one of them is not from here.", "r": 12},
	{"id": "sky_garden", "at": "out", "where": ["boxroof", "box_1117032073", 0, 0], "name": "The Garden Nobody Knows About", "text": "Tomatoes, a parasol and a deck chair, four metres above Central Avenue.", "r": 12},
	{"id": "roof_golf", "at": "out", "where": ["boxroof", "box_1117031634", 0, 0], "name": "Hole 19", "text": "Par 2. The windmill has claimed a great many balls and now one drone.", "r": 18,
		"hint": "Mini golf on a roof. Fly through the windmill."},
	{"id": "roof_pool", "at": "out", "where": ["boxroof", "box_1117032021", 0, 0], "name": "The Rooftop Pool", "text": "SPLASH. No lifeguard on duty. No lifeguard on roof.", "r": 18,
		"hint": "A paddling pool on a roof. Go on: land in it."},
	{"id": "pigeon_loft", "at": "out", "where": ["boxroof", "box_1117040386", 0, 0], "name": "Ring for Service", "text": "DING! Seven pigeons, one bell, and now they are all up.", "r": 18,
		"hint": "A pigeon loft with a little brass bell. Bump the bell."},
	{"id": "billboard_cow", "at": "out", "where": ["uv", 1148, 84, 90], "name": "Udderly Charming", "text": "Welcome to Sutherlin. Somebody has given the cow a moustache and glasses, and it suits her.", "r": 15},
	{"id": "water_tower", "at": "out", "where": ["uv", -652, 148, 0], "name": "On Top of the Water Tower", "text": "CLASS OF '99 RULES. You can see every roof in town from here. The hatch is open, by the way.", "r": 20,
		"hint": "The old water tower. Land on the lid and take in the view."},
	{"id": "tower_hatch", "at": "out", "where": ["uv", -652, 148, 0], "name": "The Top Secret Club", "text": "A rug, a sofa, fairy lights and a stack of comics, inside the water tower. Members: 1. Now 2.", "r": 40, "after": "water_tower", "hard": true,
		"hint": "The hatch on top of the water tower is open. What is in a water tower with no water? (Land on the lid first.)"},
	{"id": "treehouse", "at": "out", "where": ["yard", "h604", 0.5, 0.5], "name": "NO GROWN-UPS", "text": "A treehouse with a sleeping bag, a lantern and a sign. You are not a grown-up. You are barely a helicopter.", "r": 15,
		"hint": "A treehouse. The window is open."},
	{"id": "treehouse_bucket", "at": "out", "where": ["yard", "h604", 0.5, 0.5], "name": "Snack Delivery", "text": "Cheese puffs, delivered by air. The treehouse will remember this.", "r": 35, "after": "treehouse", "hard": true,
		"hint": "'Send snacks up in the bucket.' Find the treehouse first; then grab the bag in the bucket with the claw and fly it up through the window."},
	{"id": "backyard_railroad", "at": "out", "where": ["yard", "h867", 0.5, 0.5], "name": "The S & U Main Line", "text": "End of the line! The gnome on the handcar says you owe him a push back.", "r": 18,
		"hint": "A back-yard railway with a handcar. Give it a nudge and keep up."},
	{"id": "hedge_maze", "at": "out", "where": ["yard", "h275", 0.5, 0.5], "name": "The Maze", "text": "You made it. (You flew over, did you not. The duck saw.)", "r": 15,
		"hint": "A hedge maze with a bird bath in the middle."},
	{"id": "halfpipe", "at": "out", "where": ["yard", "h650", 0.5, 0.5], "name": "Drop In", "text": "Lip, bowl, lip. The skateboard on the deck approves.", "r": 18,
		"hint": "A back-yard halfpipe. Drop in off one lip, through the bottom, up to the other."},
	{"id": "drive_in", "at": "out", "where": ["yard", "h786", 0.5, 0.5], "name": "The Back-Yard Drive-In", "text": "Tonight: 'Attack of the 50 Foot Heifer'. Bring your own chair.", "r": 35, "when": "night", "hard": true,
		"hint": "A bedsheet screen, a projector and three lawn chairs. The show starts after dark: hover in the audience."},
	{"id": "troll_bridge", "at": "out", "where": ["uv", 324, -44, 30], "name": "The Troll Under the Bridge", "text": "Toll: one snack. He has enormous pink hair and no enforcement powers.", "r": 15,
		"hint": "A little footbridge. Something lives under it."},
	{"id": "shed_band", "at": "out", "where": ["yard", "h1007", 0.5, 0.5], "name": "The Lawn Darts", "text": "TSSSH! World tour: this shed. Next rehearsal: when Dale's mum says.", "r": 18,
		"hint": "A garage band in a garden shed. Hit the cymbal."},
	{"id": "shed_jars", "at": "out", "where": ["yard", "h202", 0.5, 0.5], "name": "Sorted by Vibes", "text": "Four hundred jars of screws, nails and washers, labelled 'sorted by vibes'.", "r": 12,
		"hint": "A garden shed with the door open."},
	{"id": "the_squeeze", "at": "out", "where": ["yard", "h809", 0.5, 0.5], "name": "The Squeeze", "text": "Ninety centimetres wide, six metres long, one tricycle. Threaded.", "r": 18,
		"hint": "The gap between two fences. Fly it end to end."},
	{"id": "tunnel_wall", "at": "out", "where": ["uv", -900, -68, 200], "name": "Painted Tunnel, Real Tunnel", "text": "CRASH! It was plywood all along. Inside: a crate marked ACME and a suspicious amount of glitter.", "r": 40, "hard": true,
		"hint": "A wall painted like a tunnel. A slow drone bounces off. A fast one... (25 km/h or more)"},
	{"id": "culvert", "at": "out", "where": ["front", "h526", 0.5, 0.5], "name": "Frog Was Here", "text": "Through the culvert and out the other side. Somebody small got here first.", "r": 18,
		"hint": "A culvert under a grassy bank. Fly through it."},
	{"id": "storm_drain", "at": "out", "where": ["front", "h713", 0.8, 0.5], "name": "Where the Balls Go", "text": "Every ball this street ever lost, and two green eyes that are probably a cat.", "r": 15,
		"hint": "A storm drain with a slot just big enough. Something glints at the back."},
	{"id": "bread_oven", "at": "out", "where": ["uv", -340, -132, 0], "name": "Still Warm", "text": "Down the stack of the old bread oven: one pizza, still warm. Whose? Nobody's now.", "r": 18,
		"hint": "An old brick oven with a hollow stack. Drop down it from the top."},
	{"id": "pumpkin_truck", "at": "out", "where": ["front", "h333", 0.5, 0.5], "name": "Three Dollars Each", "text": "A truck that ran great, a bed full of pumpkins. The big one is not for sale.", "r": 12},
	{"id": "boat_trailer", "at": "out", "where": ["front", "h506", 0.5, 0.5], "name": "Unsinkable II", "text": "A boat that has not seen water since 2011 and has tomatoes growing in it. Nobody mentions Unsinkable I.", "r": 12},
	{"id": "laundry_hoop", "at": "out", "where": ["yard", "h581", 0.5, 0.5], "name": "Through the Wash", "text": "Clean through the hula hoop, between the long johns. Fresh.", "r": 18,
		"hint": "Somebody pegged a hula hoop on the washing line."},
	{"id": "shoe_wire", "at": "out", "where": ["front", "h407", 0.5, 0.5], "name": "The Roller Skate Ring", "text": "Three pairs of sneakers and a skate on the wire. Threaded the hoop.", "r": 18,
		"hint": "Shoes on a wire, and a ring of bent hose hanging among them."},
	{"id": "feed_scale", "at": "out", "where": ["uv", 308, 28, 0], "name": "Honest Weight", "text": "0.03 kg. The needle barely bothered.", "r": 18,
		"hint": "A platform scale. 'No hovering.' Land on it."},
	{"id": "kevin_doghouse", "at": "out", "where": ["yard", "h761", 0.5, 0.5], "name": "Kevin", "text": "WOOF. Kevin is forty kilos of love and was asleep until now.", "r": 18,
		"hint": "A very large dog, asleep half out of a very large doghouse."},
	{"id": "pet_cemetery", "at": "out", "where": ["yard", "h962", 0.5, 0.5], "name": "Goldie, Goldie II and Goldie III", "text": "Five tiny headstones. Bubbles, it turns out, was a rock.", "r": 12},
	{"id": "ghost_goldfish", "at": "out", "where": ["yard", "h962", 0.5, 0.5], "name": "Goldie IV (Deceased)", "text": "She glows, she bobs, she has forgiven everyone. Blub.", "r": 35, "when": "night", "hard": true,
		"hint": "Five small graves in a back yard. They say something swims above them after dark."},
	{"id": "wind_chimes", "at": "out", "where": ["yard", "h645", 0.5, 0.28], "name": "Five Notes", "text": "Ting, tang, tong, tung... close enough. The neighbours clap politely.", "r": 18,
		"hint": "Wind chimes. Ring all five."},
	{"id": "domino_yard", "at": "out", "where": ["yard", "h839", 0.5, 0.5], "name": "DO NOT", "text": "Clack-clack-clack-clack-clack. Twelve plywood dominoes, as instructed not to.", "r": 18,
		"hint": "Twelve giant dominoes and a sign that says DO NOT."},
	{"id": "scarecrow", "at": "out", "where": ["yard", "h346", 0.5, 0.5], "name": "The Staring Contest", "text": "You blinked. He is wearing FPV goggles, it was never fair.", "r": 18,
		"hint": "A scarecrow in goggles. Hover in front of him and hold his gaze."},
	{"id": "teddy_hot_tub", "at": "out", "where": ["yard", "h317", 0.5, 0.5], "name": "Bears Only", "text": "Two teddy bears in a hot tub with a rubber duck. They do not look up.", "r": 12},
	{"id": "rocket_mower", "at": "out", "where": ["yard", "h778", 0.5, 0.5], "name": "0 to 60: Yes", "text": "A riding mower with two rockets and a stripe. The lawn is very short and partly on fire.", "r": 12},
	{"id": "tire_swing", "at": "out", "where": ["yard", "h416", 0.5, 0.5], "name": "Nothing but Tire", "text": "Straight through the tire swing without touching rubber.", "r": 18,
		"hint": "A tire swing. You are smaller than a child."},
	{"id": "birdhouse_hotel", "at": "out", "where": ["yard", "h142", 0.5, 0.5], "name": "The Roost Regency", "text": "Twelve rooms, no vacancy, terrible reviews from the cat.", "r": 12},
	{"id": "giant_pumpkin", "at": "out", "where": ["yard", "h810", 0.5, 0.5], "name": "Doug", "text": "412 kg and a blue rosette. His name is Doug and he is not for pie.", "r": 12},
	{"id": "bird_table", "at": "out", "where": ["yard", "h718", 0.5, 0.5], "name": "One of the Birds", "text": "Three sparrows land beside you. For six whole seconds you were a very odd bird.", "r": 35, "hard": true,
		"hint": "A bird table with crumbs on it and no birds. Land on it and hold still. Stiller. (Six seconds.)"},
	{"id": "rain_frogs", "at": "out", "where": ["yard", "h42", 0.5, 0.5], "name": "The Frog Choir", "text": "Five frogs, one conductor, a puddle of a pond. They only sing in the rain.", "r": 40, "when": "rain", "hard": true,
		"hint": "A little pond with lily pads and nobody home. The choir only turns up when it rains."},
	{"id": "fireflies", "at": "out", "where": ["yard", "h264", 0.5, 0.5], "name": "The Jar With the Lid Off", "text": "Fourteen fireflies and a jar they are free to leave. They stay for the company.", "r": 35, "when": "night", "hard": true,
		"hint": "An empty jam jar on a stump, lid off 'on purpose'. Try again after dark."},
	{"id": "hammer_time_sign", "at": "out", "where": ["front", "h755", 0.1, 0.5], "name": "STOP: Hammer Time", "text": "A stop sign with one small, lovingly made addition.", "r": 12},
	{"id": "sprinkler", "at": "out", "where": ["front", "h929", 0.5, 0.5], "name": "The Sprinkler", "text": "Fsssh-tk-tk-tk! It got you. It gets everyone.", "r": 18,
		"hint": "A lawn sprinkler, off. Fly low over it."},
	{"id": "xmas_switch", "at": "out", "where": ["front", "h414", 0.5, 0.5], "name": "Until December", "text": "Forty lights and a melted reindeer, in the wrong month. Beautiful.", "r": 18,
		"hint": "A big switch on a post: DO NOT FLIP (until December)."},
	{"id": "honey_stand", "at": "out", "where": ["front", "h492", 0.2, 0.5], "name": "The Honesty Box", "text": "Honey, five dollars, take change if you must. The bees are watching.", "r": 12},
	{"id": "trout_mailbox", "at": "out", "where": ["front", "h169", 0.2, 0.5], "name": "The Bass Family Mailbox", "text": "A mailbox shaped like a trout, belonging to the Bass family. Nobody has explained.", "r": 12},
	{"id": "lemonade", "at": "out", "where": ["front", "h603", 0.2, 0.5], "name": "Back in 5 Min", "text": "Landed on the counter. Still nobody. The sign is from 2019.", "r": 18,
		"hint": "A lemonade stand, unattended. Land on the counter and wait to be served."},
	{"id": "phone_booth", "at": "out", "where": ["front", "h529", 0.2, 0.5], "name": "It's for You", "text": "'glonk?' ...click. Wrong number. Probably.", "r": 18,
		"hint": "A phone booth, and the phone is ringing. Hover inside and pick up."},
	{"id": "little_library", "at": "out", "where": ["front", "h269", 0.2, 0.5], "name": "Take a Book", "text": "There is one book: 'Drone Repair for Dummies'. Somebody is trying to tell you something.", "r": 12},
	{"id": "tv_couch", "at": "out", "where": ["front", "h282", 0.5, 0.5], "name": "Free (TV Works, Sort Of)", "text": "A couch at the curb and a TV still showing the weather. You watched three seconds of it.", "r": 18,
		"hint": "A free couch facing a free TV. Land on the couch and watch."},
	{"id": "puddle_regatta", "at": "out", "where": ["front", "h970", 0.5, 0.5], "name": "The Puddle Regatta", "text": "Three walnut-shell boats racing round a puddle. The red one cheats.", "r": 40, "when": "rain", "hard": true,
		"hint": "A dip in a front lawn. When it rains it fills up, and somebody holds a regatta."},
	{"id": "flamingo_arrow", "at": "out", "where": ["front", "h398", 0.5, 0.5], "name": "Forty Flamingos", "text": "Forty plastic flamingos planted in an arrow. It points along the street: there are more.", "r": 15},
	{"id": "flamingo_2", "at": "out", "where": ["front", "h393", 0.5, 0.5], "name": "The Flamingo Circle", "text": "Twelve flamingos in a ring round one lying down, all of them staring up at a roof.", "r": 30, "after": "flamingo_arrow", "hard": true,
		"hint": "The arrow of forty flamingos on E 2nd Ave points at another front lawn close by. (Find the arrow first.)"},
	{"id": "flamingo_king", "at": "out", "where": ["roof", "h383", 0.0], "name": "The Golden Flamingo", "text": "On the ridge, in gold, wearing a crown: the one the other fifty-two answer to.", "r": 40, "after": "flamingo_2", "hard": true,
		"hint": "The flamingo circle near E 1st Ave is staring at a roof. Whatever is up there only shows once you have met the circle."},
	{"id": "bigfoot_xing", "at": "out", "where": ["front", "h278", 0.1, 0.5], "name": "BIGFOOT XING", "text": "A crossing sign, and fresh muddy prints heading off toward the back yards.", "r": 15},
	{"id": "bigfoot_prints", "at": "out", "where": ["yard", "h974", 0.5, 0.5], "name": "Size 22", "text": "Seven prints across the lawn, and a dropped beef jerky. He went that way: toward the neighbours.", "r": 30, "after": "bigfoot_xing", "hard": true,
		"hint": "Something big crossed a back yard near the BIGFOOT XING sign on W 1st Ave. (Find the sign first.)"},
	{"id": "bigfoot_camp", "at": "out", "where": ["yard", "h976", 0.5, 0.5], "name": "Blurry on Purpose", "text": "A huge lawn chair, pink slippers the size of canoes and a memoir in progress. He is out. He is always out.", "r": 40, "after": "bigfoot_prints", "hard": true,
		"hint": "The size 22 prints near Ash St lead to another back yard close by. (Follow the prints first.)"},
	{"id": "kite_tree", "at": "out", "where": ["tree", "h210"], "name": "The Kite-Eating Tree", "text": "One red kite, five bows of tail, zero chance of getting it down.", "r": 12},
	{"id": "drone_tree", "at": "out", "where": ["tree", "h474"], "name": "The Rival's Last Flight", "text": "A whoop in a treetop, still blinking. The note says: 'If found, keep it. I quit.'", "r": 12},
	{"id": "tree_owls", "at": "out", "where": ["tree", "h577"], "name": "The Parliament", "text": "Four owls in a row, eight eyes. The small one has questions about you.", "r": 35, "when": "night", "hard": true,
		"hint": "A good perching branch at the top of this tree, empty by day. Owls keep other hours."},
	{"id": "spring_duck", "at": "out", "where": ["civicg", "playground", 4.4, 1.0, 0], "name": "The Wobbly Duck", "text": "Boing-oing-oing. The spring duck has not had a go this good since recess.", "r": 18,
		"hint": "A spring rider shaped like a duck. Give it a bump."},
	{"id": "field_goal", "at": "out", "where": ["civicg", "school", 0.0, -20.0, 0], "name": "It's Good!", "text": "Straight between the uprights, at speed. Bulldogs 3, Visitors 0. History.", "r": 18,
		"hint": "Goalposts and a football on a tee. Through the uprights, above the bar, and not slowly."},
	{"id": "flagpole_top", "at": "out", "where": ["civic", "school", 9.0, 9.0, 10.06, 0], "name": "The Salute", "text": "Three seconds at the top of the flagpole, level and steady. At ease.", "r": 18,
		"hint": "The gold ball on top of the school flagpole. Hover over it and hold a salute."},
	{"id": "church_bell", "at": "out", "where": ["civic", "church", 0.0, 14.1, 11.2, 0], "name": "BONG", "text": "BONG! ...sorry. Sorry, everyone. (BONG.)", "r": 18,
		"hint": "The church bell. You are small, but you are fast."},
	{"id": "mound_strike", "at": "out", "where": ["civicg", "park", 0.0, 14.02, 0], "name": "Strike Three", "text": "You stood on the mound for two seconds and felt like you could throw a no-hitter.", "r": 18,
		"hint": "The pitcher's mound. Land on the rubber and take a breath."},
	{"id": "run_bases", "at": "out", "where": ["civicg", "park", 0.0, 0.0, 0], "name": "Inside-the-Park Home Run", "text": "First, second, third, HOME! The crowd (one gnome) goes wild.", "r": 20,
		"hint": "Home plate. Run the bases: first is on the right. Do not dawdle."},
	{"id": "hydrant_school", "at": "out", "where": ["civicg", "fire", 10.5, 1.5, 0], "name": "Hydrant School", "text": "One, two, three, four. Top of the class; the fire dog would be proud.", "r": 20,
		"hint": "Four practice hydrants, numbered. Tap the tops in order."},
	{"id": "crop_circle", "at": "out", "where": ["civicg", "park", 0.0, 29.0, 0], "name": "The Outfield Circle", "text": "It hums, it glows, it is definitely not the groundskeeper's work. glonk.", "r": 40, "when": "night", "hard": true,
		"hint": "The grass in centre field grows in a ring. By day it is just grass. Hover over the middle at night."},
	{"id": "x_marks", "at": "out", "where": ["yard", "h643", 0.5, 0.6], "name": "X Marks the Spot", "text": "A chest! Inside: a lot of chocolate coins, and a note: 'the real treasure was the attic'.", "r": 40, "after": "treasure_map", "hard": true,
		"hint": "The map in the attic shows an X in a back yard on W 6th Ave. (Find the map first.) Land on the X and wait while you dig."},
	{"id": "gnome_door", "at": "out", "where": ["yard", "h700", 0.5, 0.5], "name": "G. Nome & Co.", "text": "All eight are home, the door is open and the light is on. They have voted you an honorary gnome, 8 to 0.", "r": 40, "after": "set:gnomes", "hard": true,
		"hint": "A tiny red door at the foot of a tree. Nobody answers until all eight escaped gnomes are found."},
	{"id": "cat_lady_porch", "at": "out", "where": ["front", "h404", 0.5, 0.3], "name": "Dinner Is at Six", "text": "Six bowls, six cats, all present. They came down by themselves the minute you stopped looking.", "r": 40, "after": "set:cats", "hard": true,
		"hint": "Six bowls on a little deck, and nobody eating. Find all six cats on the roofs of the town first."},
	{"id": "treasure_map", "at": "h350", "name": "The Map in the Attic", "text": "A trunk, a map and a red X in a back yard on W 6th Ave. Somebody buried something.", "r": 15},
	{"id": "attic_xmas", "at": "h491", "name": "Christmas, All Year", "text": "The star is on. A lit tree in the attic in the wrong month: somebody could not wait, and now neither could you.", "r": 20,
		"hint": "A Christmas tree in an attic, and its star on the floor. Grab the star with the claw and put it on top."},
	{"id": "attic_telescope", "at": "h708", "name": "The Attic Observatory", "text": "Through the eyepiece: the moon, a satellite and Mrs. Larsen's weathervane.", "r": 18,
		"hint": "A telescope in an attic. Hover at the eyepiece."},
	{"id": "attic_accordions", "at": "h895", "name": "Polka Champion, 1971 to 1979", "text": "Five accordions and a trophy. The neighbours remember.", "r": 12},
	{"id": "closet_coats", "at": "h69", "name": "Further In", "text": "Behind the fur coats, behind the picture: a lamp-post, and snow. You back out very quietly.", "r": 35, "hard": true,
		"hint": "A closet full of fur coats. There is a picture on the back wall, and a cold draught from behind it. (Pictures break.)"},
	{"id": "closet_shoes", "at": "h321", "name": "Left Shoes Only", "text": "Forty-eight shoes, every one of them a left. Do not ask about the rights.", "r": 12},
	{"id": "closet_kitten", "at": "h384", "name": "The Monster in the Closet", "text": "Two glowing eyes in the dark... on a kitten the size of a mitten. Fearsome.", "r": 18,
		"hint": "MONSTER (do not open). Hover in the doorway and wait for it."},
	{"id": "under_stairs", "at": "h37", "name": "No Wizards Here", "text": "A cupboard under the stairs with a tiny bed, a lamp and a firmly worded sign.", "r": 12,
		"hint": "The cupboard under the stairs."},
	{"id": "mouse_hole", "at": "h731", "name": "Welcome", "text": "A mouse hole with a doormat, a lit window and a wedge of cheese by the door.", "r": 12,
		"hint": "Something tiny glows at the bottom of a wall."},
	{"id": "piggy_bank", "at": "h200", "name": "The College Fund (or a Boat)", "text": "SMASH. Eleven dollars and a button. It will have to be a small boat.", "r": 18,
		"hint": "A piggy bank on a dresser. You know what you have to do."},
	{"id": "cookie_jar", "at": "h187", "name": "Too High for You", "text": "CRASH. Empty, except for a note: 'I.O.U. six cookies. - Dad'.", "r": 18,
		"hint": "The cookie jar on the top shelf: 'too high for you'. Is it."},
	{"id": "cereal_museum", "at": "h521", "name": "Part of a Complete Breakfast", "text": "Thirty-six cereal boxes from 1979 to 1994, unopened. The prizes are still inside.", "r": 12},
	{"id": "bonsai_forest", "at": "h866", "name": "The Smallest Forest", "text": "Eleven bonsai and a rake the size of a fork. Please do not water. (He means it, Dale.)", "r": 12},
	{"id": "hall_golf", "at": "h274", "name": "Hole 1 of 1", "text": "Through the windmill. Par 1. You are now the club champion and the club.", "r": 18,
		"hint": "A putting green down the room. Fly through the windmill."},
	{"id": "piano_cab", "at": "h312", "name": "The Only Song I Know", "text": "Yellow, red, green: 'Hot Cross Buns', nearly. Encore!", "r": 20,
		"hint": "A piano with three painted keys and a note. Play them in the right order."},
	{"id": "fish_sings", "at": "h22", "name": "Take Me to the River", "text": "The fish on the wall turns its head and SINGS. You will hear it in your sleep.", "r": 18,
		"hint": "A fish on a plaque with a red button under it."},
	{"id": "yarn_bomb", "at": "h743", "name": "The Cosy Chair", "text": "An armchair knitted over completely, in nine colours. There may still be a person in it.", "r": 12},
	{"id": "snow_globes", "at": "h536", "name": "It Is Snowing in Sutherlin", "text": "Forty-five snow globes, and one of them is this town, with a tiny drone in it.", "r": 12},
	{"id": "ant_farm", "at": "h214", "name": "HI", "text": "A wall-sized ant farm. The tunnels spell HI. The ants deny everything.", "r": 12},
	{"id": "magic_8", "at": "h907", "name": "Reply Hazy, Fly Again", "text": "You asked the giant 8-ball if you would crash today. It was not reassuring.", "r": 18,
		"hint": "A magic 8-ball the size of a beach ball. Hover over it and ask."},
	{"id": "keypad_safe", "at": "h123", "name": "Three, One, Two", "text": "CLUNK. The safe is open: one cheque, uncashed, for seven dollars.", "r": 35, "hard": true,
		"hint": "A safe with three buttons, and somewhere near it a note somebody was told not to write down."},
	{"id": "dart_board", "at": "h359", "name": "Bullseye", "text": "THUNK. Dead centre, from across the room. The house record was 'the wall'.", "r": 18,
		"hint": "A dartboard. You have something better than darts."},
	{"id": "cat_tree", "at": "h537", "name": "The Top Bunk", "text": "SWAT. The cat on the top bunk of the cat tree has rank, and used it.", "r": 18,
		"hint": "A cat tree taller than a person. Guess who has the top."},
	{"id": "night_stars", "at": "h82", "name": "The Big Dipper, Indoors", "text": "Forty glow-in-the-dark stars on the ceiling, stuck up by somebody who knew their constellations.", "r": 35, "when": "night", "hard": true,
		"hint": "Little pale stickers all over this ceiling. They would only glow in the dark."},
	{"id": "midnight_raccoon", "at": "h419", "name": "The Midnight Snacker", "text": "A raccoon on the fridge with a slice of pie, caught red-handed. He offers you some.", "r": 35, "when": "night", "hard": true,
		"hint": "Crumbs on top of the fridge, and a paw print. Whoever it is comes after dark."},
	{"id": "false_wall", "at": "h486", "name": "The Good Snacks", "text": "CRUNCH. Behind the fake wall: the snacks the family hides from each other.", "r": 40, "hard": true,
		"hint": "One patch of this wall is thinner than the rest, with a picture on it. Slow gets you nowhere. (18 km/h or more.)"},
	{"id": "jigsaw_last", "at": "h262", "name": "Piece 5,000", "text": "Click. Three years, 4,999 pieces, and you put the last one in. They will never know.", "r": 20,
		"hint": "A jigsaw with one piece missing. The piece is on top of the bookcase: grab it with the claw and drop it in."},
	{"id": "fan_monkey", "at": "h448", "name": "Round and Round", "text": "A stuffed monkey riding the ceiling fan. He has been up there since a birthday party in 2009.", "r": 12},
	{"id": "volcano", "at": "h572", "name": "Second Place (Robbed)", "text": "FWOOSH. Baking soda everywhere. It was the best volcano; the judges were wrong.", "r": 18,
		"hint": "A science-fair volcano. Hover over the crater and wait."},
	{"id": "spoon_wall", "at": "h354", "name": "All Fifty States. And Guam.", "text": "Sixty souvenir spoons, each one from somewhere. The gold ones are from Reno.", "r": 12},
	{"id": "drone_shrine", "at": "h358", "name": "Gone but Not Forgotten", "text": "Five retired whoops on a shelf with candles and medals. Cause of death, mostly: ceiling fans.", "r": 12},
	{"id": "high_score", "at": "shop:Quarter Eater Arcade", "name": "AAA", "text": "Red, blue, yellow. NEW HIGH SCORE: 999,999. Enter initials: you have no hands.", "r": 20,
		"hint": "An arcade cabinet with a cheat code taped to it. Tap the buttons in order."},
	{"id": "late_fee", "at": "shop:Be Kind Rewind", "name": "The Late Fee", "text": "One tape in the returns box, 9,214 days overdue. It has not been rewound.", "r": 12},
	{"id": "fur_trout", "at": "shop:Stuffed Shirts Taxidermy", "name": "The Fur-Bearing Trout", "text": "Caught, it says, in very cold water. The fur is rabbit. The pride is real.", "r": 12},
	{"id": "dead_letters", "at": "shop:Post Office", "name": "Undeliverable", "text": "Letters to Santa, to Bigfoot and to 'the cow people'. The top one is for you.", "r": 12},
	{"id": "cuckoo_noon", "at": "shop:About Time Clocks", "name": "Cuckoo", "text": "CUCKOO! It is never noon in this shop, and now it is always noon.", "r": 18,
		"hint": "A cuckoo clock with a long pendulum. Give the pendulum a push."},
	{"id": "air_guitar", "at": "shop:Strings Attached", "name": "The Air Guitar", "text": "An empty stand under a spotlight. Four hundred dollars. Case extra.", "r": 12},
	{"id": "gingerbread_town", "at": "shop:The Rolling Pin", "name": "Do Not Eat Main Street", "text": "All of Central Avenue in gingerbread, with a liquorice drone on a wire.", "r": 12},
	{"id": "sock_portal", "at": "shop:Suds & Duds", "name": "Dryer Seven", "text": "It hums, it glows violet, and it is full of single socks. So THAT is where they go.", "r": 15,
		"hint": "Dryer 7 is out of order, and glowing. The door is open."},
	{"id": "armor_visor", "at": "shop:Lucky Penny Antiques", "name": "Please Do Not Touch", "text": "CLANG. The visor drops. You touched. Everybody touches.", "r": 18,
		"hint": "A suit of armour with its visor up and a sign."},
	{"id": "shush_corner", "at": "shop:Library Annex", "name": "SHHHH", "text": "Three whole seconds of perfect quiet. The librarian nods, once.", "r": 18,
		"hint": "The quiet corner. Hover by the armchair and do not move."},
	{"id": "board_break", "at": "shop:Kick Start Dojo", "name": "Boards Do Not Hit Back", "text": "HI-YAH! Four boards, one whoop. Sensei is speechless.", "r": 20,
		"hint": "Four boards across two blocks. Come down on them fast. (15 km/h or more.)"},
	{"id": "headline_wall", "at": "shop:The Sutherlin Sun", "name": "Front Page News", "text": "'DRONE SEEN OVER TOWN; COWS UNIMPRESSED'. You made the paper. Above the fold!", "r": 12},
	{"id": "nat_20", "at": "shop:Critical Hit Games", "name": "Natural Twenty", "text": "You bumped the big die. It spun, it wobbled, it came up 20. Roll for initiative.", "r": 18,
		"hint": "A d20 the size of a pumpkin. Give it a roll."},
	{"id": "hamster_ball", "at": "shop:Fins & Whiskers", "name": "Sir Squeaks Is Loose", "text": "Three laps of the shop floor and he rolled right back into his cage. He just wanted a race.", "r": 20,
		"hint": "A hamster in a ball, loose on the floor. Catch him. Then catch him again."},
	{"id": "jack_box", "at": "shop:Wooden Nickel Toys", "name": "Wait for It", "text": "...BOING! You knew it was coming. You jumped anyway.", "r": 18,
		"hint": "A jack-in-the-box, wound up. Hover over the lid and wait."},
	{"id": "organ_pipes", "at": "shop:Sutherlin Family Church", "name": "Four Pipes", "text": "Four notes in a row, almost a hymn. Choir practice is Thursday.", "r": 18,
		"hint": "A little pipe organ. Sound all four pipes: fly over the top of each."},
	{"id": "pancake_stack", "at": "shop:Eggs Over Sutherlin", "name": "The Lumberjack", "text": "Twelve pancakes high. Finish it and it is free. You landed on it: that is a start.", "r": 18,
		"hint": "A stack of twelve pancakes. Land on top."},
	{"id": "donut_hole", "at": "shop:Glazed & Confused", "name": "The Hole Is Free", "text": "Clean through the giant donut. No sprinkles were harmed.", "r": 18,
		"hint": "A donut as tall as the door. Fly through the hole."},
	{"id": "hair_gary", "at": "shop:Curl Up & Dye", "name": "Gary", "text": "All the swept-up hair, in one ball, with googly eyes. His name is Gary. Do not sweep Gary.", "r": 12},
	{"id": "nap_time", "at": "shop:Tiny Timbers Daycare", "name": "Nap Time", "text": "Five teddy bears, tucked in. You hovered so quietly that not one of them woke.", "r": 18,
		"hint": "Nap time. Hover over the bears and keep very still."},
	{"id": "pie_window", "at": "out", "where": ["yard", "h852", 0.5, 0.5], "name": "Pie Delivery", "text": "One apple pie, table to window sill, not a crumb lost. Grandma waves a tea towel at you.", "r": 20,
		"hint": "A pie on a picnic table and a window sill that wants it. Grab it with the claw (fire at it), carry it over, fire again to set it down."},
	{"id": "snowman_hat", "at": "out", "where": ["front", "h435", 0.5, 0.5], "name": "Est. July", "text": "The plywood snowman has his top hat back. He has been bare-headed since the wind in March.", "r": 20,
		"hint": "A snowman made of plywood, and a top hat in the grass. The claw can pick the hat up: put it on him."},
	{"id": "cat_rescue", "at": "out", "where": ["yard", "h766", 0.5, 0.5], "name": "Pip Comes Down", "text": "Pip the kitten, delivered to her basket. She will be back up the tree by supper.", "r": 20,
		"hint": "A kitten at the top of a tree and an empty basket at the bottom. Grab her gently with the claw and bring her down."},
	{"id": "paper_route", "at": "out", "where": ["front", "h218", 0.5, 0.5], "name": "The Paper Route", "text": "The Sutherlin Sun, on the doormat for once instead of the gutter. Front page: you.", "r": 20,
		"hint": "A newspaper thrown short of the house. Claw it up and drop it on the doormat."},
	{"id": "paint_tower", "at": "out", "where": ["uv", -652, 148, 0], "name": "Class of Right Now", "text": "Three splats and a smiley on the back of the water tower. The class of '99 has competition.", "r": 40, "hard": true,
		"hint": "The back of the water tower is bare. Three paintballs would fix that. (Needs the paintball launcher from the shop.)"},
	{"id": "paint_billboard", "at": "out", "where": ["uv", 1148, 84, 90], "name": "Your Ad Here", "text": "A hill, a sun and a cow, on the blank side of the billboard. Sutherlin's newest and only mural.", "r": 40, "hard": true,
		"hint": "The back of the billboard says YOUR AD HERE. Three paintballs make a start. (Needs the paintball launcher from the shop.)"},
	{"id": "paint_hydrants", "at": "out", "where": ["civicg", "fire", 10.5, 1.5, 0], "name": "Tagged", "text": "Four practice hydrants, four new colours. The fire chief pretends not to like it.", "r": 35, "hard": true,
		"hint": "Four practice hydrants in dull paint. Tag every one with a paintball. (Needs the paintball launcher from the shop.)"},
	{"id": "paint_fence", "at": "out", "where": ["yard", "h418", 0.5, 0.5], "name": "Any Colour but White", "text": "Five boards, five colours. Somebody's aunt is going to love it or move out.", "r": 35, "hard": true,
		"hint": "Five bare white fence boards and a sign: PAINT ME. One paintball each. (Needs the paintball launcher from the shop.)"},
	{"id": "neon_sign", "at": "out", "where": ["boxroof", "box_1071436170", 0, 0], "name": "EAT", "text": "Bzzt... EAT, in pink neon, for the first time since 2004. Half the street looks up.", "r": 40, "hard": true,
		"hint": "A dead neon sign on a roof: 'needs a jolt'. Set off a shock pulse next to it. (Needs the shock pulse from the shop.)"},
	{"id": "jump_start", "at": "out", "where": ["front", "h175", 0.5, 0.5], "name": "Battery: Yes", "text": "The headlights flicker, the radio comes on mid-song, and the old car remembers what year it is.", "r": 40, "hard": true,
		"hint": "A car with its hood up and jumper cables going nowhere. A shock pulse beside it would do. (Needs the shock pulse from the shop.)"},
	{"id": "blank_canvas", "at": "h289", "name": "Untitled, Now Titled", "text": "Three splats: a field, a sun, a cow. The artist will say they meant it.", "r": 35, "hard": true,
		"hint": "A blank canvas on an easel, 'waiting for inspiration'. Three paintballs. (Needs the paintball launcher from the shop.)"},
	{"id": "popcorn", "at": "h505", "name": "All of It, at Once", "text": "POP-POP-POP-POP! Fifteen years of kernels in one second. The smell will last a week.", "r": 35, "hard": true,
		"hint": "A popcorn machine full of kernels with a broken heater. A shock pulse beside it. (Needs the shock pulse from the shop.)"},
	{"id": "alarm_clocks", "at": "h32", "name": "Six O'Clock, Finally", "text": "Thirty alarm clocks, all ringing, for the first time ever. Somebody upstairs falls out of bed.", "r": 35, "hard": true,
		"hint": "Thirty alarm clocks and none of them work. One shock pulse would wake the lot. (Needs the shock pulse from the shop.)"},
	{"id": "robo_vacs", "at": "shop:Suck It Up Vacuums", "name": "The Stampede", "text": "Five robot vacuums wake up at once and start chasing each other round the shop floor.", "r": 35, "hard": true,
		"hint": "Five robot vacuums with flat batteries. A shock pulse in the middle of them. (Needs the shock pulse from the shop.)"},
]


## Town-wide sets: every member is a one-off of its own ("set" in its
## entry); finding the last one pays the bonus, once (saved in "sets").
const SETS := {
	"gnomes": {"name": "The Great Gnome Escape", "text": "All eight escaped gnomes accounted for. They are not coming back, but they send their regards.", "reward": 100},
	"cats": {"name": "Six Cats, Six Roofs", "text": "Every roof cat in Sutherlin found. Not one of them needed rescuing, and they want that on record.", "reward": 80},
	"rocks": {"name": "The Painted Rock Trail", "text": "All five painted rocks. Whoever hides them says thank you for looking.", "reward": 60},
	"vanes": {"name": "Which Way Is the Wind", "text": "Three weathervanes spinning. Sutherlin's forecast: yes.", "reward": 50},
	"balloons": {"name": "Up, Up and Stuck", "text": "Four runaway balloons found in four treetops. The party goes on.", "reward": 50},
}


static func reward_of(def: Dictionary) -> int:
	return int(def.get("r", ONEOFF_REWARD))


## The ids of the members of set `key`.
static func set_members(key: String) -> Array:
	var out = []
	for o in ONEOFFS:
		if str(o.get("set", "")) == key:
			out.append(str(o.id))
	return out


static func oneoff_def(id: String) -> Dictionary:
	for o in ONEOFFS:
		if o.id == id:
			return o
	return {}


## The one-off built into the house / shop `at` ({} = none).
static func oneoff_at(at: String) -> Dictionary:
	for o in ONEOFFS:
		if o.at == at:
			return o
	return {}


# =====================================================================================
# Stash rules
# =====================================================================================

## A well-mixed number from a string (String.hash() of "h101", "h102"...
## comes out nearly consecutive: no good for "one house in three").
static func mix(key: String) -> int:
	return key.md5_text().substr(0, 7).hex_to_int()


## {} or {"type": "jar" | "tin" | "safe" | "attic", "value"} for a house.
static func house_stash(lot_id: String, kit: String, enter := "") -> Dictionary:
	if enter != "":
		return {}       # the four hand-made houses have their own secrets
	var h = mix("stash:" + lot_id)
	if h % 100 >= HOUSE_PCT:
		return {}
	var type: String = ["jar", "tin", "safe", "attic", "jar", "tin"][(h / 100) % 6]
	if type == "attic" and not (kit in ["cape", "farm"]):
		type = "safe"
	var v = int(STASH_VALUES[(h / 600) % STASH_VALUES.size()]) + (5 if type in ["safe", "attic"] else 0)
	return {"type": type, "value": v}


## {} or {"type": "till" | "backroom" | "safe", "value"} for a shop unit
## (key: "<box id>/<unit index>").
static func shop_stash(key: String) -> Dictionary:
	var h = mix("stash:" + key)
	if h % 100 >= SHOP_PCT:
		return {}
	var type: String = ["till", "backroom", "till", "safe"][(h / 100) % 4]
	return {"type": type, "value": int(STASH_VALUES[(h / 400) % STASH_VALUES.size()]) + (5 if type == "safe" else 0)}


# =====================================================================================
# Bitsets (hex strings: 4 flags a character)
# =====================================================================================

static func bit_get(hex: String, i: int) -> bool:
	var c = i >> 2
	if i < 0 or c >= hex.length():
		return false
	return ((hex.substr(c, 1).hex_to_int() >> (i & 3)) & 1) == 1


static func bit_set(hex: String, i: int) -> String:
	if i < 0:
		return hex
	var c = i >> 2
	if hex.length() <= c:
		hex += "0".repeat(c + 1 - hex.length())
	var v = hex.substr(c, 1).hex_to_int() | (1 << (i & 3))
	return hex.substr(0, c) + ("%x" % v) + hex.substr(c + 1)


static func bit_count(hex: String) -> int:
	var n = 0
	for k in hex.length():
		var v = hex.substr(k, 1).hex_to_int()
		n += (v & 1) + ((v >> 1) & 1) + ((v >> 2) & 1) + ((v >> 3) & 1)
	return n


## drone.inventory["town_finds"], made valid.
static func save_of(inv: Dictionary) -> Dictionary:
	var t = inv.get(SAVE_KEY)
	if not (t is Dictionary):
		t = {"v": 1}
		inv[SAVE_KEY] = t
	for k in ["h", "s"]:
		if not (t.get(k) is String):
			t[k] = ""
	if not (t.get("one") is Array):
		t["one"] = []
	if not (t.get("sets") is Array):
		t["sets"] = []       # (saves from before the sets: none finished)
	return t


# =====================================================================================
# One-offs (worker thread)
# =====================================================================================

## A place for something w x d x h in the feature room: against a wall,
## else free on the floor, else (a room too full or too small) its middle.
static func _spot(c: Dictionary, w: float, d: float, h: float, opts := {}) -> Dictionary:
	var room = c.room
	var res: Dictionary = room.put("any", w, d, minf(h, room.h), opts)
	if res.is_empty() and c.get("pub") != null and c.pub != room:
		res = c.pub.put("any", w, d, minf(h, c.pub.h), opts)
		if not res.is_empty():
			room = c.pub
	if res.is_empty():
		res = room.put_floor(w, d, h, {"gap": 0.05, "wall": 0.1, "tries": 40})
	if res.is_empty():
		var ctr: Vector3 = room.center()
		var xf = Transform3D(Basis(), ctr - Vector3(0, 0, d * 0.5))
		res = {"x": room.x.at(xf), "xf": xf, "rect": Rect2(ctr.x - w * 0.5, ctr.z - d * 0.5, w, d)}
		room.reserve(res.rect, h)
	res["room"] = room
	return res


## A separate little mesh that moves (find_anim.gd): returns [node, XB to
## draw it with (pivot at the origin), its builder (call finish())].
static func _anim(c: Dictionary, name: String, pivot: Vector3, mode: String, params := {}) -> Array:
	var n = Node3D.new()
	n.set_script(load(ANIM_PATH))
	n.name = "anim_" + name
	n.position = pivot
	n.mode = mode
	n.params = params
	c.x.b.target.add_child(n)
	var b = Builder.new(n, null, 5)
	b.jitter = 0.0
	b.visibility_end = 45.0
	return [n, XB.new(b, Transform3D.IDENTITY), b]


static func _label(px, text: String, pos: Vector3, size := 0.004, col := Color(0.12, 0.1, 0.1)) -> void:
	var l: Label3D = px.label(text, pos, 0.0, size, col)
	l.outline_size = 0
	l.font_size = 48
	l.visibility_range_end = 14.0


static func _table(px, w: float, d: float, h: float, col: Color) -> void:
	px.cube(-w * 0.5, w * 0.5, h - 0.05, h, 0.0, d, col)
	for lx in [-w * 0.5 + 0.04, w * 0.5 - 0.1]:
		for lz in [0.04, d - 0.1]:
			px.cube(lx, lx + 0.06, 0.0, h - 0.05, lz, lz + 0.06, col)
	RK.solid(px, w, h, d)


## Builds one-off `id` into the room c.room. c: {"x": XB (draws only),
## "xs": XB (collides), "room", "pub", "bed", "rng", "pal", "w", "d",
## "attic_y" (-1: no attic), "info"}. Returns the trigger: {"id", "pos"
## (building frame), "r", "type": near | hover | loop | gates | swat,
## "pts", "hold", "anim" (node name), "anim_when": near | found}.
static func build_oneoff(id: String, c: Dictionary) -> Dictionary:
	var r: RandomNumberGenerator = c.rng
	var pal: Dictionary = c.pal
	var t = {"id": id, "type": "near", "r": 6.3, "pos": Vector3.ZERO}
	match id:
		"train_set":
			var s = _spot(c, 2.3, 1.5, 1.0)
			var px = s.x
			_table(px, 2.3, 1.5, 0.8, pal.wood)
			px.cube(-1.1, 1.1, 0.8, 0.81, 0.05, 1.45, Color("#5f8a4a"))
			for k in 28:
				var a = k * TAU / 28.0
				px.box(Vector3(0.05, 0.012, 0.16), Vector3(cos(a) * 0.9, 0.816, 0.75 + sin(a) * 0.52), pal.wood_d, Vector3(0, -rad_to_deg(atan2(cos(a) * 0.52, -sin(a) * 0.9)) + 90.0, 0))
			px.cube(-0.25, 0.1, 0.81, 0.95, 0.6, 0.85, Color("#c0392b"))
			px.cube(-0.28, 0.13, 0.95, 1.0, 0.57, 0.88, pal.dark)
			for k in 4:
				px.cube(0.3 + k * 0.12, 0.34 + k * 0.12, 0.81, 0.93 + (k % 2) * 0.05, 0.9, 0.94, pal.green_d)
			var an = _anim(c, "train", (s.xf as Transform3D) * Vector3(0, 0.83, 0.75), "orbit", {"rx": 0.9, "rz": 0.52, "speed": 1.6,
				"basis": (s.xf as Transform3D).basis})
			var ax = an[1]
			ax.cube(-0.05, 0.05, 0.0, 0.09, -0.12, 0.1, Color("#1c1c1c"))
			ax.cube(-0.045, 0.045, 0.09, 0.14, -0.12, -0.04, Color("#c0392b"))
			ax.cube(-0.02, 0.02, 0.09, 0.15, 0.03, 0.07, Color("#1c1c1c"))
			ax.cube(-0.045, 0.045, 0.0, 0.08, -0.34, -0.15, Color("#1f618d"))
			ax.cube(-0.045, 0.045, 0.0, 0.08, -0.56, -0.37, Color("#d4ac0d"))
			an[2].finish()
			t.type = "loop"
			t["pts"] = []
			for k in 4:
				var a = k * TAU / 4.0
				t.pts.append((s.xf as Transform3D) * Vector3(cos(a) * 0.9, 1.05, 0.75 + sin(a) * 0.52))
			t["pr"] = 0.45
			t.pos = (s.xf as Transform3D) * Vector3(0, 1.0, 0.75)
			t.r = 2.2
			t["anim"] = an[0].name
			t["anim_when"] = "found"
		"conspiracy_wall":
			var s = _spot(c, 2.4, 0.1, 2.2, {"flat": true, "from": 0.6})
			var px = s.x
			px.cube(-1.2, 1.2, 0.7, 2.15, 0.0, 0.03, Color("#b98a5a"))
			var pins = []
			for k in 14:
				var q = Vector3(r.randf_range(-1.05, 1.05), r.randf_range(0.85, 2.0), 0.03)
				pins.append(q)
				px.box(Vector3(0.2, 0.16, 0.006), q, [Color("#f4f6f7"), Color("#f9e79f"), Color("#d5dbdb")][k % 3], Vector3(0, 0, r.randf_range(-12, 12)))
				if k % 4 == 0:
					px.cube(q.x - 0.06, q.x + 0.06, q.y - 0.012, q.y + 0.012, 0.036, 0.04, Color("#566573"))
					px.cube(q.x - 0.03, q.x + 0.03, q.y + 0.012, q.y + 0.035, 0.036, 0.04, Color("#566573"))
			for k in 13:
				var a: Vector3 = pins[k]
				var b: Vector3 = pins[(k * 5 + 3) % 14]
				px.box(Vector3(a.distance_to(b), 0.008, 0.004), (a + b) * 0.5 + Vector3(0, 0, 0.012), Color("#c0392b"),
					Vector3(0, 0, rad_to_deg(atan2(b.y - a.y, b.x - a.x))))
			_label(px, "THEY TAKE THE COWS", Vector3(0, 2.05, 0.045), 0.0035, Color(0.7, 0.1, 0.1))
			t.pos = (s.xf as Transform3D) * Vector3(0, 1.4, 0.6)
			t.r = 1.4
		"bookcase_room":
			var s = _spot(c, 2.4, 1.7, 2.6)
			var px = s.x
			var H = float(s.room.h)
			var pc = px.at(Transform3D.IDENTITY)
			pc.collide_default = true
			# The gap where one book is missing: 40 x 26 cm, right through.
			pc.wall_x(1.42, -1.2, 1.2, 0.0, H, 0.16, [[0.25, 0.65, 1.22, 1.48]], pal.wood_d, true)
			for q in Builder.subtract_rects(-1.2, 1.2, 0.0, H, [[0.25, 0.65, 1.22, 1.48]]):
				RK.solid(px, q[1] - q[0], q[3] - q[2], 0.24, q[2], 1.5, (q[0] + q[1]) * 0.5)
			pc.wall_z(-1.14, 0.0, 1.34, 0.0, H, 0.12, [], pal.paint2, true)
			pc.wall_z(1.14, 0.0, 1.34, 0.0, H, 0.12, [], pal.paint2, true)
			for k in 6:
				var sy = 0.1 + k * 0.38
				px.cube(-1.2, 0.25, sy - 0.03, sy, 1.5, 1.74, pal.wood)
				px.cube(0.65, 1.2, sy - 0.03, sy, 1.5, 1.74, pal.wood)
				var fx = px.at(Transform3D(Basis(Vector3.UP, PI), Vector3(0, 0, 1.72)))
				if k == 3:
					RK.fill_shelf(fx, -1.15, -0.67, sy, -0.05, 0.22, "books", r)
					RK.fill_shelf(fx, -0.23, 1.15, sy, -0.05, 0.22, "books", r)
				else:
					RK.fill_shelf(fx, -1.15, 1.15, sy, -0.05, 0.22, "books", r)
			for sx in [-1.2, 1.16]:
				px.cube(sx, sx + 0.04, 0.0, H, 1.5, 1.74, pal.wood)
			# Inside: a chest, a candle, crystals.
			px.cube(-0.5, 0.1, 0.0, 0.4, 0.2, 0.6, pal.wood_d)
			px.cube(-0.5, 0.1, 0.4, 0.45, 0.2, 0.6, pal.gold)
			px.glow(-0.42, 0.02, 0.45, 0.52, 0.26, 0.54, Color("#ffd86b"))
			px.glow(0.5, 0.56, 0.0, 0.3, 0.3, 0.36, Color("#ffb347"))
			for k in 5:
				px.glow(0.2 + k * 0.12, 0.26 + k * 0.12, 0.0, 0.1 + (k % 3) * 0.06, 0.8, 0.86, Color("#9be7ff"))
			t.pos = (s.xf as Transform3D) * Vector3(0, 1.0, 0.65)
			t.r = 0.62
			t["hint_r"] = 2.6
		"jackalope":
			var s = _spot(c, 1.6, 0.5, 2.3)
			var px = s.x
			px.cube(-0.8, 0.8, 0.0, 1.2, 0.0, 0.45, pal.brick)
			px.cube(-0.45, 0.45, 0.1, 0.85, 0.44, 0.46, pal.dark)
			px.glow(-0.25, 0.25, 0.12, 0.3, 0.46, 0.465, Color("#ff7a2a"))
			px.cube(-0.9, 0.9, 1.2, 1.27, 0.0, 0.52, pal.wood_d)
			RK.solid(px, 1.6, 1.27, 0.5)
			px.cube(-0.2, 0.2, 1.55, 2.05, 0.0, 0.04, pal.wood_d)
			var fur = Color("#b08d6a")
			px.cube(-0.09, 0.09, 1.68, 1.86, 0.04, 0.26, fur)
			px.cube(-0.06, 0.06, 1.68, 1.78, 0.26, 0.36, fur)
			for sx in [-1.0, 1.0]:
				px.box(Vector3(0.05, 0.26, 0.03), Vector3(sx * 0.07, 1.98, 0.1), fur, Vector3(-15, 0, -sx * 12))
				px.box(Vector3(0.025, 0.24, 0.025), Vector3(sx * 0.16, 2.0, 0.16), Color("#e8dcc0"), Vector3(10, 0, -sx * 35))
				px.box(Vector3(0.02, 0.1, 0.02), Vector3(sx * 0.22, 2.05, 0.18), Color("#e8dcc0"), Vector3(10, 0, sx * 20))
				px.cube(sx * 0.05 - 0.012, sx * 0.05 + 0.012, 1.8, 1.824, 0.26, 0.265, pal.dark)
			px.cube(-0.12, 0.12, 1.42, 1.5, 0.0, 0.015, pal.gold)
			Breakable.add(px, "vase", Transform3D(Basis(), Vector3(-0.6, 1.27, 0.26)), {})
			Breakable.add(px, "lamp", Transform3D(Basis(), Vector3(0.6, 1.27, 0.26)), {})
			t.pos = (s.xf as Transform3D) * Vector3(0, 1.7, 0.8)
			t.r = 1.2
		"tomato_closet":
			var s = _spot(c, 1.9, 1.3, 2.6)
			var px = s.x
			var H = float(s.room.h)
			var pc = px.at(Transform3D.IDENTITY)
			pc.collide_default = true
			pc.wall_x(1.24, -0.95, 0.95, 0.0, H, 0.12, [[-0.35, 0.35, 0.0, 2.0]], pal.paint2, true)
			pc.wall_z(-0.89, 0.0, 1.18, 0.0, H, 0.12, [], pal.paint2, true)
			pc.wall_z(0.89, 0.0, 1.18, 0.0, H, 0.12, [], pal.paint2, true)
			px.cube(-0.83, 0.83, 0.0, 2.2, 0.0, 0.012, pal.steel)
			px.glow(-0.6, 0.6, 2.05, 2.1, 0.3, 0.8, Color("#e06bff"))
			for k in 4:
				var cx = -0.6 + k * 0.4
				px.cube(cx - 0.13, cx + 0.13, 0.0, 0.3, 0.2, 0.46, pal.dark)
				px.cube(cx - 0.015, cx + 0.015, 0.3, 1.5, 0.32, 0.35, Color("#c9a877"))
				for i in 6:
					var ly = 0.45 + i * 0.18
					px.cube(cx - 0.16, cx + 0.16, ly, ly + 0.1, 0.22, 0.46, pal.green if i % 2 else pal.green_d)
					if i % 2 == 0:
						px.cube(cx + 0.06, cx + 0.14, ly - 0.07, ly + 0.01, 0.42, 0.5, Color("#e74c3c"))
			px.cube(0.55, 0.8, 0.0, 0.5, 0.75, 1.0, pal.white)
			_label(px, "'TOMATOES'", Vector3(0, 2.2, 1.31), 0.004, Color(0.15, 0.4, 0.15))
			t.pos = (s.xf as Transform3D) * Vector3(0, 1.0, 0.7)
			t.r = 0.75
		"wrong_clocks":
			var s = _spot(c, 2.6, 0.12, 2.3, {"flat": true, "from": 0.6})
			var px = s.x
			for k in 23:
				var cx = -1.15 + (k % 6) * 0.46 + ((k / 6) % 2) * 0.2
				var cy = 0.8 + (k / 6) * 0.42
				var s2 = r.randf_range(0.1, 0.17)
				px.box(Vector3(s2 * 2.0, s2 * 2.0, 0.04), Vector3(cx, cy, 0.02), [pal.wood_d, pal.gold, pal.dark, pal.red, pal.white][k % 5], Vector3(0, 0, 45 if k % 4 == 0 else 0))
				px.cube(cx - s2 * 0.8, cx + s2 * 0.8, cy - s2 * 0.8, cy + s2 * 0.8, 0.04, 0.045, Color("#f7f2e2"))
				px.box(Vector3(0.014, s2 * 0.7, 0.006), Vector3(cx, cy, 0.05), pal.dark, Vector3(0, 0, r.randf_range(0, 360)))
				px.box(Vector3(0.014, s2 * 0.45, 0.006), Vector3(cx, cy, 0.052), pal.dark, Vector3(0, 0, r.randf_range(0, 360)))
			t.pos = (s.xf as Transform3D) * Vector3(0, 1.4, 0.7)
			t.r = 1.4
		"glonk_radio":
			var s = _spot(c, 1.7, 1.3, 1.5)
			RK.prop("radio_desk", s.x, r, pal)
			var px = s.x
			px.cube(0.45, 0.8, 0.76, 1.2, 0.05, 0.3, pal.wood_d)
			for k in 5:
				px.glow(0.5 + k * 0.055, 0.53 + k * 0.055, 0.85, 0.9 + ((k * 3) % 4) * 0.06, 0.3, 0.304, Color("#7dff5a"))
			px.glow(-0.75, -0.39, 0.89, 1.01, 0.4, 0.406, Color("#9dff6a"))
			_label(px, "GLONK?", Vector3(-0.57, 1.25, 0.1), 0.003, Color(0.2, 0.6, 0.2))
			t.type = "hover"
			t["hold"] = 2.0
			t.pos = (s.xf as Transform3D) * Vector3(0.4, 1.15, 0.7)
			t.r = 0.8
			t["hint_r"] = 2.5
		"blanket_fort":
			var s = _spot(c, 2.0, 1.8, 1.3)
			var px = s.x
			for sx in [-0.85, 0.85]:
				RK.chair(px, sx, 0.3, PI * 0.5 * signf(sx), pal.wood_d)
				RK.chair(px, sx, 1.4, PI * 0.5 * signf(sx), pal.wood_d)
			px.box(Vector3(1.1, 0.02, 1.7), Vector3(-0.45, 1.05, 0.85), Color("#5a7fb0"), Vector3(0, 0, 22))
			px.box(Vector3(1.1, 0.02, 1.7), Vector3(0.45, 1.05, 0.85), Color("#c0453a"), Vector3(0, 0, -22))
			px.cube(-0.95, 0.95, 0.0, 0.9, 0.0, 0.02, Color("#e9d98f"))
			px.cube(-0.6, 0.6, 0.0, 0.08, 0.3, 1.3, Color("#9c8f7a"))
			px.glow(-0.05, 0.05, 0.08, 0.16, 0.5, 0.7, Color("#fff2a8"))
			px.cube(0.2, 0.5, 0.08, 0.2, 0.4, 0.6, Color("#e67e22"))
			RK.duck(px, Vector3(-0.3, 0.08, 0.9), 0.4, 1.5, Color("#d7a86e"))
			px.cube(-0.3, 0.3, 1.25, 1.55, 1.74, 1.76, pal.card)
			px.cube(-0.02, 0.02, 0.9, 1.25, 1.74, 1.76, pal.wood)
			_label(px.at(Transform3D(Basis(), Vector3.ZERO)), "NO DRONES", Vector3(0, 1.4, 1.775), 0.0042, Color(0.75, 0.1, 0.1))
			t.pos = (s.xf as Transform3D) * Vector3(0, 0.45, 0.8)
			t.r = 0.55
		"fridge_cat":
			var top: Vector3
			if c.info.has("fridge_top"):
				top = c.info.fridge_top
			else:
				var s = _spot(c, 0.75, 0.72, 1.85)
				RK.prop("fridge", s.x, r, pal)
				top = (s.xf as Transform3D) * Vector3(0, 1.85, 0.36)
			c.info.erase("fridge_top")       # (no jar up there: the cat's)
			RK.cat(c.x, top, r.randf() * TAU, Color("#e08a3c"), true)
			t.type = "swat"
			t.pos = top + Vector3(0, 0.2, 0)
			t.r = 0.75
			t["hint_r"] = 2.4
		"bowling_shrine":
			var s = _spot(c, 1.8, 0.6, 2.2)
			var px = s.x
			RK.shelving(px, 1.8, 0.4, 1.2, 3, "trophies", r, pal.wood_d)
			RK.solid(px, 1.8, 1.2, 0.5)
			px.cube(-0.2, 0.2, 1.2, 1.3, 0.05, 0.35, K_velvet(px))
			px.box(Vector3(0.24, 0.24, 0.24), Vector3(0, 1.42, 0.2), Color("#1a237e"), Vector3(20, 30, 0))
			px.glow(-0.03, 0.0, 1.47, 1.5, 0.3, 0.33, Color("#fdfefe"))
			for k in 6:
				var cx = -0.75 + k * 0.1 + (0.5 if k > 2 else 0.0) + (0.4 if k > 2 else 0.0)
				px.cube(cx - 0.04, cx + 0.04, 1.2, 1.42, 0.12, 0.2, pal.white)
				px.cube(cx - 0.042, cx + 0.042, 1.35, 1.38, 0.118, 0.202, pal.red)
			px.cube(-0.4, 0.4, 1.7, 2.15, 0.0, 0.02, pal.gold)
			_label(px, "300", Vector3(0, 1.93, 0.03), 0.009, Color(0.1, 0.1, 0.3))
			px.glow(-0.1, 0.1, 2.16, 2.2, 0.05, 0.25, pal.glow, "lamp")
			t.pos = (s.xf as Transform3D) * Vector3(0, 1.4, 0.8)
		"gnome_council":
			var s = _spot(c, 1.6, 1.6, 0.9)
			var px = s.x
			px.cube(-0.5, 0.5, 0.3, 0.36, 0.3, 1.3, pal.wood_d)
			px.cube(-0.06, 0.06, 0.0, 0.3, 0.74, 0.86, pal.wood_d)
			for k in 7:
				var a = k * TAU / 7.0
				RK.gnome(px, Vector3(cos(a) * 0.68, 0.0, 0.8 + sin(a) * 0.68), -a - PI * 0.5 + PI, Color(RK.FILLS.gnomes.cols[k % 4]), 1.5)
			RK.gnome(px, Vector3(0, 0.36, 0.8), 0.0, Color("#6c3483"), 1.3)
			px.cube(0.1, 0.14, 0.36, 0.42, 0.9, 1.0, pal.wood)
			t.pos = (s.xf as Transform3D) * Vector3(0, 0.7, 0.8)
			t.r = 1.2
		"disco_den":
			var room = c.room
			var ctr: Vector3 = room.center()
			var H = float(room.h)
			var n = 5
			var cs = minf(minf(room.r.size.x, room.r.size.y) - 0.4, 3.0) / n
			for k in n * n:
				var cx = ctr.x + ((k % n) - n * 0.5) * cs
				var cz = ctr.z + ((k / n) - n * 0.5) * cs
				c.x.glow(cx + 0.02, cx + cs - 0.02, 0.046, 0.05, cz + 0.02, cz + cs - 0.02,
					[Color("#ff3b7f"), Color("#34c7ff"), Color("#ffd60a"), Color("#7dff5a"), Color("#b36bff")][(k * 3 + k / n) % 5].darkened(0.25))
			var an = _anim(c, "ball", Vector3(ctr.x, H - 0.42, ctr.z), "spin", {"speed": 1.2})
			an[1].box(Vector3(0.36, 0.36, 0.36), Vector3.ZERO, Color("#dfe6ea"), Vector3(0, 0, 0))
			an[1].box(Vector3(0.36, 0.36, 0.36), Vector3.ZERO, Color("#c9d3da"), Vector3(45, 45, 0))
			for k in 8:
				var a = k * TAU / 8.0
				an[1].glow(cos(a) * 0.2 - 0.02, cos(a) * 0.2 + 0.02, -0.02 + (k % 3) * 0.06 - 0.06, 0.02 + (k % 3) * 0.06 - 0.06, sin(a) * 0.2 - 0.02, sin(a) * 0.2 + 0.02, Color("#fdfefe"))
			an[2].finish()
			c.x.cube(ctr.x - 0.01, ctr.x + 0.01, H - 0.24, H, ctr.z - 0.01, ctr.z + 0.01, pal.metal, false)
			t.pos = Vector3(ctr.x, 1.2, ctr.z)
			t.r = 1.5
			t["anim"] = an[0].name
			t["anim_when"] = "near"
		"bigfoot_casts":
			var s = _spot(c, 2.0, 0.7, 2.1)
			var px = s.x
			_table(px, 2.0, 0.7, 0.8, pal.wood)
			for k in 3:
				var cx = -0.65 + k * 0.65
				px.cube(cx - 0.14, cx + 0.14, 0.8, 0.86, 0.12, 0.6, pal.white)
				for i in 5:
					px.cube(cx - 0.13 + i * 0.055, cx - 0.09 + i * 0.055, 0.8, 0.86, 0.6, 0.66 - absf(i - 1.5) * 0.012, pal.white)
			for k in 5:
				var cx = -0.8 + k * 0.4
				px.cube(cx - 0.15, cx + 0.15, 1.3 + (k % 2) * 0.3, 1.52 + (k % 2) * 0.3, 0.0, 0.012, Color("#3f4a3a"))
				px.cube(cx - 0.03, cx + 0.03, 1.34 + (k % 2) * 0.3, 1.46 + (k % 2) * 0.3, 0.012, 0.016, Color("#1c1c1c"))
			var hook = _spot(c, 0.8, 0.4, 2.0)
			var hx = hook.x
			hx.cube(-0.3, 0.3, 0.5, 1.5, 0.05, 0.3, Color("#5a3d28"))
			hx.cube(-0.18, 0.18, 1.5, 1.85, 0.05, 0.3, Color("#5a3d28"))
			hx.cube(-0.42, -0.3, 0.7, 1.45, 0.08, 0.26, Color("#5a3d28"))
			hx.cube(0.3, 0.42, 0.7, 1.45, 0.08, 0.26, Color("#5a3d28"))
			hx.cube(-0.25, 0.25, 0.0, 0.5, 0.05, 0.4, Color("#5a3d28"))
			hx.cube(-0.01, 0.01, 1.85, 2.0, 0.1, 0.12, pal.metal)
			t.pos = (s.xf as Transform3D) * Vector3(0, 1.2, 0.9)
		"rubber_ducks":
			var s = _spot(c, 1.9, 0.9, 0.7)
			var px = s.x
			px.cube(-0.9, 0.9, 0.0, 0.6, 0.0, 0.06, pal.white)
			px.cube(-0.9, 0.9, 0.0, 0.6, 0.79, 0.85, pal.white)
			px.cube(-0.9, -0.84, 0.0, 0.6, 0.06, 0.79, pal.white)
			px.cube(0.84, 0.9, 0.0, 0.6, 0.06, 0.79, pal.white)
			px.cube(-0.84, 0.84, 0.0, 0.45, 0.06, 0.79, Color("#8fd3f4"))
			RK.solid(px, 1.8, 0.6, 0.85)
			for k in 36:
				RK.duck(px, Vector3(r.randf_range(-0.75, 0.75), 0.45 + r.randf() * 0.1, r.randf_range(0.14, 0.7)), 0.0, r.randf_range(0.9, 1.5))
			for k in 9:
				RK.duck(px, Vector3(-0.8 + k * 0.2, 0.0, 1.1 + sin(k * 0.9) * 0.08), 0.0, 1.2)
			t.pos = (s.xf as Transform3D) * Vector3(0, 0.8, 0.5)
			t.r = 1.1
		"tiny_town":
			var s = _spot(c, 2.2, 1.2, 1.5)
			var px = s.x
			_table(px, 2.2, 1.2, 0.8, pal.wood_d)
			px.cube(-1.05, 1.05, 0.8, 0.81, 0.05, 1.15, Color("#6f9a56"))
			px.cube(-1.05, 1.05, 0.81, 0.814, 0.52, 0.68, Color("#3a3d42"))
			for k in 16:
				var cx = -0.95 + (k % 8) * 0.27
				var cz = 0.3 if k < 8 else 0.9
				var hh = r.randf_range(0.05, 0.12)
				px.cube(cx - 0.09, cx + 0.09, 0.81, 0.81 + hh, cz - 0.1, cz + 0.1, Color(["#c9b99a", "#b5654a", "#9fb8cc", "#e9d98f", "#a9bfa3", "#d8d0bf"][k % 6]))
				px.cube(cx - 0.1, cx + 0.1, 0.81 + hh, 0.83 + hh, cz - 0.11, cz + 0.11, Color("#4a4a4a"))
			px.cube(0.3, 0.305, 0.81, 1.25, 0.6, 0.605, pal.metal)
			px.cube(0.26, 0.345, 1.25, 1.262, 0.56, 0.645, pal.dark)
			px.glow(0.295, 0.31, 1.262, 1.27, 0.595, 0.61, Color("#39ff88"))
			t.pos = (s.xf as Transform3D) * Vector3(0.3, 1.25, 0.6)
			t.r = 1.0
		"whoop_track":
			t.type = "gates"
			t["pts"] = []
			var cols = [Color("#ff5e00"), Color("#39ff88"), Color("#34c7ff")]
			for k in 3:
				var room = c.room if k < 2 or c.pub == null else c.pub
				var res: Dictionary = room.put_floor(0.9, 0.3, 1.5, {"gap": 0.25, "wall": 0.5, "tries": 40})
				if res.is_empty():
					var ctr: Vector3 = room.center() + Vector3((k - 1) * 0.9, 0, 0)
					var xf = Transform3D(Basis(Vector3.UP, k * 1.0), ctr)
					res = {"x": room.x.at(xf), "xf": xf}
				var px = res.x
				var y0 = 0.5 + k * 0.25
				for sx in [-0.3, 0.27]:
					px.glow(sx, sx + 0.03, y0, y0 + 0.6, 0.13, 0.16, cols[k])
					px.cube(sx, sx + 0.03, 0.0, y0, 0.13, 0.16, pal.dark)
				px.glow(-0.3, 0.3, y0 + 0.57, y0 + 0.6, 0.13, 0.16, cols[k])
				px.glow(-0.3, 0.3, y0, y0 + 0.03, 0.13, 0.16, cols[k])
				px.cube(-0.35, 0.35, 0.0, 0.03, 0.0, 0.3, pal.dark)
				t.pts.append((res.xf as Transform3D) * Vector3(0, y0 + 0.3, 0.145))
			t["pr"] = 0.3
			t.pos = t.pts[0]
			t.r = 3.0
		"velvet_king":
			var s = _spot(c, 1.6, 0.6, 2.2)
			var px = s.x
			px.cube(-0.7, 0.7, 1.0, 2.1, 0.0, 0.04, pal.gold)
			px.cube(-0.62, 0.62, 1.08, 2.02, 0.04, 0.045, Color("#12080f"))
			px.cube(-0.18, 0.18, 1.1, 1.6, 0.045, 0.05, pal.white)
			px.cube(-0.1, 0.1, 1.6, 1.82, 0.045, 0.05, Color("#e8c9a0"))
			px.cube(-0.13, 0.13, 1.8, 1.92, 0.045, 0.052, Color("#1c1c1c"))
			px.cube(-0.3, -0.18, 1.3, 1.55, 0.045, 0.05, pal.white)
			px.cube(0.18, 0.34, 1.45, 1.6, 0.045, 0.05, pal.white)
			px.cube(-0.5, 0.5, 0.0, 0.7, 0.05, 0.5, K_velvet(px))
			RK.solid(px, 1.0, 0.7, 0.5)
			for sx in [-0.4, 0.4]:
				px.cube(sx - 0.025, sx + 0.025, 0.7, 0.9, 0.2, 0.25, pal.white)
				px.glow(sx - 0.012, sx + 0.012, 0.9, 0.95, 0.213, 0.237, Color("#ffb347"))
			for sx in [-0.14, 0.04]:
				px.cube(sx, sx + 0.1, 0.7, 0.76, 0.18, 0.44, Color("#2a4d9c"))
				px.cube(sx, sx + 0.1, 0.76, 0.82, 0.18, 0.3, Color("#2a4d9c"))
			t.pos = (s.xf as Transform3D) * Vector3(0, 1.4, 0.8)
		"pickle_wall":
			var s = _spot(c, 2.4, 0.4, 2.0)
			var px = s.x
			RK.solid(px, 2.4, 2.0, 0.4)
			for sx in [-1.2, 1.16]:
				px.cube(sx, sx + 0.04, 0.0, 2.0, 0.0, 0.4, pal.wood)
			for k in 5:
				var sy = 0.1 + k * 0.38
				px.cube(-1.16, 1.16, sy - 0.03, sy, 0.0, 0.4, pal.wood)
				for i in 9:
					var cx = -1.02 + i * 0.255
					if (k == 2 and i % 2 == 0) or (k == 3 and i % 3 == 0):
						Breakable.add(px, "bottle", Transform3D(Basis(Vector3.UP, r.randf() * TAU).scaled(Vector3(1.6, 1.0, 1.6)), Vector3(cx, sy, 0.24)), {})
					else:
						px.cube(cx - 0.07, cx + 0.07, sy, sy + 0.2, 0.14, 0.3, Color("#6f8f3a") if (i + k) % 3 else Color("#8aa34a"))
						px.cube(cx - 0.072, cx + 0.072, sy + 0.2, sy + 0.23, 0.138, 0.302, pal.gold)
						px.cube(cx - 0.05, cx + 0.05, sy + 0.06, sy + 0.14, 0.3, 0.304, pal.white)
			t.pos = (s.xf as Transform3D) * Vector3(0, 1.1, 0.9)
			t.r = 1.3
		"sock_museum":
			var s = _spot(c, 2.4, 0.9, 2.1)
			var px = s.x
			for k in 10:
				var cx = -1.0 + (k % 5) * 0.5
				var cy = 1.05 + (k / 5) * 0.6
				px.cube(cx - 0.2, cx + 0.2, cy - 0.24, cy + 0.24, 0.0, 0.03, pal.gold if k % 2 else pal.wood_d)
				px.cube(cx - 0.16, cx + 0.16, cy - 0.2, cy + 0.2, 0.03, 0.034, pal.white)
				var sc = Color.from_hsv(r.randf(), 0.6, 0.85)
				px.cube(cx - 0.05, cx + 0.03, cy - 0.08, cy + 0.15, 0.034, 0.04, sc)
				px.cube(cx - 0.05, cx + 0.1, cy - 0.14, cy - 0.06, 0.034, 0.04, sc)
				px.cube(cx - 0.05, cx + 0.03, cy + 0.11, cy + 0.15, 0.04, 0.042, sc.darkened(0.3))
			for sx in [-1.0, 0.0, 1.0]:
				px.cube(sx - 0.03, sx + 0.03, 0.0, 0.9, 0.82, 0.88, pal.gold)
				px.cube(sx - 0.08, sx + 0.08, 0.0, 0.03, 0.77, 0.93, pal.gold)
			px.cube(-1.0, 1.0, 0.72, 0.76, 0.84, 0.86, pal.red)
			t.pos = (s.xf as Transform3D) * Vector3(0, 1.3, 1.0)
			t.r = 1.3
		"upside_down":
			var room = c.room
			var ctr: Vector3 = room.center()
			var H = float(room.h) - 0.03
			var flip = Basis(Vector3(1, 0, 0), Vector3(0, -1, 0), Vector3(0, 0, -1))
			var names = ["armchair", "sofa", "bookcase", "floor_lamp", "bed"]
			for k in 4:
				var a = k * PI * 0.5
				var bs = Basis(Vector3.UP, a) * flip
				var off = Basis(Vector3.UP, a) * Vector3(0, 0, minf(room.r.size.x, room.r.size.y) * 0.5 - 0.15)
				var fx = room.x.at(Transform3D(bs, Vector3(ctr.x, H, ctr.z) + off))
				RK.prop(names[k], fx, r, pal)
			c.x.cube(ctr.x - 0.8, ctr.x + 0.8, H - 0.012, H, ctr.z - 0.5, ctr.z + 0.5, pal.rug, false)
			t.pos = Vector3(ctr.x, H - 0.9, ctr.z)
			t.r = 1.3
		"hamster_castle":
			var s = _spot(c, 1.8, 1.2, 1.3)
			var px = s.x
			_table(px, 1.8, 1.2, 0.5, pal.wood)
			for tw in [[-0.7, 0.2], [0.7, 0.2], [-0.7, 1.0], [0.7, 1.0]]:
				px.cube(tw[0] - 0.14, tw[0] + 0.14, 0.5, 1.05, tw[1] - 0.14, tw[1] + 0.14, pal.card)
				for i in 4:
					var a = i * PI * 0.5
					px.cube(tw[0] + cos(a) * 0.1 - 0.04, tw[0] + cos(a) * 0.1 + 0.04, 1.05, 1.12, tw[1] + sin(a) * 0.1 - 0.04, tw[1] + sin(a) * 0.1 + 0.04, pal.card)
				px.cube(tw[0] - 0.01, tw[0] + 0.01, 1.05, 1.3, tw[1] - 0.01, tw[1] + 0.01, pal.wood)
				px.cube(tw[0] + 0.01, tw[0] + 0.12, 1.22, 1.3, tw[1] - 0.004, tw[1] + 0.004, pal.red)
			px.cube(-0.56, 0.56, 0.5, 0.85, 0.16, 0.24, pal.card)
			px.cube(-0.56, 0.56, 0.5, 0.85, 0.96, 1.04, pal.card)
			px.cube(-0.15, 0.15, 0.5, 0.52, 1.04, 1.2, pal.wood_d)
			px.cube(-0.5, 0.3, 0.6, 0.68, 0.5, 0.58, Color("#3498db"))
			var an = _anim(c, "wheel", (s.xf as Transform3D) * Vector3(0.35, 0.72, 0.6), "spin", {"speed": 5.0, "axis": Vector3(0, 0, 1),
				"basis": (s.xf as Transform3D).basis})
			for k in 8:
				var a = k * TAU / 8.0
				an[1].box(Vector3(0.16, 0.02, 0.12), Vector3(cos(a) * 0.19, sin(a) * 0.19, 0), Color("#e67e22"), Vector3(0, 0, rad_to_deg(a) + 90.0))
			an[2].finish()
			px.cube(0.29, 0.41, 0.54, 0.62, 0.55, 0.66, Color("#d7a86e"))
			px.cube(0.38, 0.44, 0.58, 0.64, 0.57, 0.64, Color("#d7a86e"))
			t.pos = (s.xf as Transform3D) * Vector3(0, 0.9, 0.6)
			t.r = 1.1
			t["anim"] = an[0].name
			t["anim_when"] = "near"
		"glonk_egg":
			var p: Vector3
			var px
			if float(c.attic_y) > 0.0:
				p = Vector3(float(c.w) * 0.5 - 2.2 if str(c.get("kit", "")) != "cape" else -float(c.w) * 0.5 + 2.6, float(c.attic_y), -0.6)
				px = c.x.at(Transform3D(Basis(), p))
			else:
				var s = _spot(c, 0.8, 0.6, 1.0)
				px = s.x.at(Transform3D(Basis(), Vector3(0, 0, 0.3)))
				p = (s.xf as Transform3D) * Vector3(0, 0, 0.3)
			px.cube(-0.22, 0.22, 0.0, 0.14, -0.14, 0.14, pal.card)
			px.cube(-0.19, 0.19, 0.1, 0.15, -0.11, 0.11, Color("#e9d98f"))
			var an = _anim(c, "egg", p + Vector3(0, 0.25, 0), "pulse", {"speed": 3.0})
			an[1].glow(-0.07, 0.07, -0.1, 0.1, -0.07, 0.07, Color("#7dff8a"))
			an[1].glow(-0.05, 0.05, 0.1, 0.14, -0.05, 0.05, Color("#7dff8a"))
			an[1].cube(-0.06, 0.06, 0.12, 0.17, -0.06, 0.06, Color("#c0392b"))
			an[1].cube(-0.015, 0.015, 0.17, 0.2, -0.015, 0.015, Color("#f4f6f7"))
			an[2].finish()
			px.cube(0.3, 0.32, 0.0, 0.5, -0.01, 0.01, pal.metal)
			px.glow(0.18, 0.34, 0.5, 0.56, -0.08, 0.08, Color("#ff7a5a"))
			t.pos = p + Vector3(0, 0.3, 0)
			t.r = 0.9
			t["anim"] = an[0].name
			t["anim_when"] = "near"
		"pizza_tower":
			var s = _spot(c, 0.7, 0.7, 2.4)
			var px = s.x
			var top = minf(float(s.room.h) - 0.25, 2.9)
			var n = int(top / 0.047)
			for k in n:
				var lean = k * 0.0045
				px.box(Vector3(0.4, 0.045, 0.4), Vector3(lean + r.randf_range(-0.01, 0.01), 0.025 + k * 0.047, 0.35 + lean * 0.5),
					pal.card if k % 4 else pal.white, Vector3(0, r.randf_range(-10, 10), 0))
			var ty = n * 0.047
			px.cube(n * 0.0045 - 0.005, n * 0.0045 + 0.005, ty, ty + 0.16, 0.35, 0.36, pal.wood)
			px.cube(n * 0.0045, n * 0.0045 + 0.1, ty + 0.09, ty + 0.16, 0.353, 0.357, pal.red)
			RK.solid(px, 0.5, ty, 0.5, 0.0, 0.1)
			t.pos = (s.xf as Transform3D) * Vector3(0.1, 1.3, 0.35)
			t.r = 1.2
		"squirrel_poker":
			var s = _spot(c, 1.4, 1.4, 1.2)
			var px = s.x
			px.cube(-0.35, 0.35, 0.5, 0.54, 0.35, 1.05, Color("#1e7a46"))
			px.cube(-0.04, 0.04, 0.0, 0.5, 0.66, 0.74, pal.wood_d)
			px.cube(-0.2, 0.2, 0.0, 0.03, 0.5, 0.9, pal.wood_d)
			RK.solid(px, 0.7, 0.54, 0.7, 0.0, 0.35)
			for k in 4:
				var a = k * PI * 0.5 + 0.3
				var q = px.at(Transform3D(Basis(Vector3.UP, -a + PI * 0.5), Vector3(cos(a) * 0.52, 0.0, 0.7 + sin(a) * 0.52)))
				var fur = [Color("#8a5a36"), Color("#a06a40"), Color("#6e6e6e"), Color("#b0703a")][k]
				q.cube(-0.06, 0.06, 0.0, 0.34, -0.05, 0.05, pal.wood)
				q.cube(-0.06, 0.06, 0.34, 0.56, -0.05, 0.06, fur)
				q.cube(-0.045, 0.045, 0.56, 0.66, -0.02, 0.09, fur)
				q.cube(-0.04, 0.04, 0.36, 0.72, -0.14, -0.06, fur.lightened(0.15))
				q.cube(-0.05, 0.05, 0.5, 0.57, 0.1, 0.105, pal.white)
			for k in 9:
				var qx = r.randf_range(-0.2, 0.2)
				var qz = r.randf_range(0.5, 0.9)
				px.cube(qx, qx + 0.03, 0.54, 0.555, qz, qz + 0.03, [pal.red, Color("#1f618d"), pal.white][k % 3])
			px.glow(-0.12, 0.12, 1.05, 1.15, 0.58, 0.82, Color("#b8e986"))
			px.cube(-0.005, 0.005, 1.15, float(s.room.h), 0.695, 0.705, pal.dark)
			t.pos = (s.xf as Transform3D) * Vector3(0, 0.8, 0.7)
			t.r = 1.1
		"ukulele_wall":
			var s = _spot(c, 2.6, 0.12, 2.3, {"flat": true, "from": 0.5})
			var px = s.x
			for k in 33:
				var cx = -1.2 + (k % 11) * 0.24
				var cy = 0.75 + (k / 11) * 0.52
				var cc = Color.from_hsv(r.randf(), r.randf_range(0.3, 0.8), r.randf_range(0.6, 0.95))
				px.cube(cx - 0.07, cx + 0.07, cy, cy + 0.14, 0.0, 0.035, cc)
				px.cube(cx - 0.055, cx + 0.055, cy + 0.13, cy + 0.22, 0.0, 0.035, cc)
				px.cube(cx - 0.015, cx + 0.015, cy + 0.22, cy + 0.4, 0.01, 0.03, pal.wood_d)
				px.cube(cx - 0.025, cx + 0.025, cy + 0.4, cy + 0.45, 0.01, 0.03, pal.wood_d)
				px.cube(cx - 0.02, cx + 0.02, cy + 0.08, cy + 0.12, 0.035, 0.037, pal.dark)
			t.pos = (s.xf as Transform3D) * Vector3(0, 1.4, 0.7)
			t.r = 1.4
		"doll_audience":
			var s = _spot(c, 2.2, 0.9, 1.4)
			var px = s.x
			for row in 3:
				px.cube(-1.1, 1.1, 0.0, 0.25 + row * 0.25, 0.6 - row * 0.3, 0.9 - row * 0.3, pal.wood_d)
				for k in 9:
					var cx = -0.96 + k * 0.24
					var y0 = 0.25 + row * 0.25
					var z0 = 0.75 - row * 0.3
					var dress = Color.from_hsv(r.randf(), 0.35, 0.9)
					px.cube(cx - 0.07, cx + 0.07, y0, y0 + 0.2, z0 - 0.06, z0 + 0.06, dress)
					px.cube(cx - 0.05, cx + 0.05, y0 + 0.2, y0 + 0.31, z0 - 0.045, z0 + 0.05, Color("#f6e6da"))
					px.cube(cx - 0.055, cx + 0.055, y0 + 0.29, y0 + 0.34, z0 - 0.055, z0 + 0.03, [Color("#3a2a1a"), Color("#d4ac0d"), Color("#7b241c")][k % 3])
					for ex in [-0.03, 0.012]:
						px.cube(cx + ex, cx + ex + 0.018, y0 + 0.25, y0 + 0.27, z0 + 0.05, z0 + 0.053, Color("#101010"))
			RK.solid(px, 2.2, 0.75, 0.9)
			t.pos = (s.xf as Transform3D) * Vector3(0, 0.9, 1.4)
			t.r = 1.3
		"aquarium_wall":
			var s = _spot(c, 2.4, 0.6, 2.0)
			var px = s.x
			px.cube(-1.2, 1.2, 0.0, 0.7, 0.0, 0.6, pal.wood_d)
			px.cube(-1.2, 1.2, 1.85, 2.0, 0.0, 0.6, pal.wood_d)
			px.glow(-1.16, 1.16, 0.7, 1.85, 0.02, 0.5, Color("#3fa9d6"))
			px.cube(-1.2, -1.16, 0.7, 1.85, 0.0, 0.6, pal.dark)
			px.cube(1.16, 1.2, 0.7, 1.85, 0.0, 0.6, pal.dark)
			RK.solid(px, 2.4, 2.0, 0.6)
			for k in 12:
				var qx = r.randf_range(-1.0, 1.0)
				var qy = r.randf_range(0.85, 1.7)
				var fc = [Color("#ff8c1a"), Color("#ffd60a"), Color("#ff5e7a"), Color("#f4f6f7")][k % 4]
				px.glow(qx, qx + 0.1, qy, qy + 0.05, 0.5, 0.51, fc)
				px.glow(qx - 0.04, qx, qy - 0.01, qy + 0.06, 0.5, 0.51, fc)
			px.glow(0.5, 0.58, 0.72, 0.9, 0.5, 0.51, Color("#d4ac0d"))
			px.glow(0.51, 0.57, 0.9, 0.97, 0.5, 0.51, Color("#c0392b"))
			for k in 6:
				px.glow(0.53, 0.55, 1.0 + k * 0.13, 1.02 + k * 0.13, 0.5, 0.51, Color("#eaf6ff"))
			for k in 5:
				px.glow(-1.0 + k * 0.3, -0.97 + k * 0.3, 0.7, 0.95 + (k % 2) * 0.15, 0.5, 0.51, Color("#2ecc71"))
			t.pos = (s.xf as Transform3D) * Vector3(0, 1.2, 1.0)
			t.r = 1.3
		"time_capsule":
			var p: Vector3
			var px
			if float(c.attic_y) > 0.0:
				p = Vector3(-float(c.w) * 0.5 + 2.4, float(c.attic_y), -0.5)
				px = c.x.at(Transform3D(Basis(Vector3.UP, PI * 0.5), p))
			else:
				var s = _spot(c, 0.8, 0.7, 0.6)
				px = s.x.at(Transform3D(Basis(), Vector3(0, 0, 0.35)))
				p = (s.xf as Transform3D) * Vector3(0, 0, 0.35)
			px.cube(-0.28, 0.28, 0.0, 0.34, -0.2, 0.2, Color("#7d8790"))
			px.cube(-0.29, 0.29, 0.14, 0.2, -0.21, 0.21, Color("#c9a24a"))
			px.cube(-0.04, 0.04, 0.0, 0.345, -0.21, 0.21, Color("#c9a24a"))
			px.cube(-0.16, 0.16, 0.34, 0.344, -0.12, 0.12, Color("#f4f6f7"))
			px.cube(-0.05, 0.05, 0.344, 0.347, -0.012, 0.012, Color("#34495e"))
			px.cube(-0.012, 0.012, 0.344, 0.347, -0.05, 0.05, Color("#34495e"))
			_label(px, "DO NOT OPEN\nUNTIL 2046", Vector3(0, 0.22, 0.215), 0.0022, Color(0.1, 0.1, 0.1))
			t.pos = p + Vector3(0, 0.4, 0)
			t.r = 0.9
		"moon_room":
			var room = c.room
			var ctr: Vector3 = room.center()
			var rr: Rect2 = room.r.grow(-0.15)
			c.x.cube(rr.position.x, rr.end.x, 0.033, 0.05, rr.position.y, rr.end.y, Color("#8f9296"), false)
			for k in 9:
				var qx = r.randf_range(rr.position.x + 0.4, rr.end.x - 0.4)
				var qz = r.randf_range(rr.position.y + 0.4, rr.end.y - 0.4)
				var s2 = r.randf_range(0.12, 0.3)
				c.x.cube(qx - s2, qx + s2, 0.05, 0.065, qz - s2, qz + s2, Color("#a5a8ac"), false)
				c.x.cube(qx - s2 * 0.7, qx + s2 * 0.7, 0.065, 0.068, qz - s2 * 0.7, qz + s2 * 0.7, Color("#6f7276"), false)
			var s = _spot(c, 0.9, 0.9, 1.3)
			var px = s.x
			px.cube(-0.2, 0.2, 0.3, 0.6, 0.25, 0.65, pal.gold)
			px.cube(-0.14, 0.14, 0.6, 0.85, 0.31, 0.59, pal.steel)
			for lx in [-0.3, 0.3]:
				for lz in [0.15, 0.75]:
					px.box(Vector3(0.025, 0.42, 0.025), Vector3(lx * 0.85, 0.2, 0.45 + (lz - 0.45) * 0.85), pal.metal, Vector3((lz - 0.45) * 60.0, 0, -lx * 60.0))
					px.cube(lx - 0.05, lx + 0.05, 0.0, 0.02, lz - 0.05, lz + 0.05, pal.gold)
			px.cube(0.38, 0.39, 0.0, 0.9, 0.2, 0.21, pal.metal)
			px.cube(0.39, 0.62, 0.72, 0.9, 0.203, 0.207, pal.white)
			px.cube(0.39, 0.5, 0.82, 0.9, 0.207, 0.209, Color("#1f3a93"))
			RK.place(room, "star_wall", "any", pal)
			RK.place(room, "star_wall", "any", pal)
			t.pos = (s.xf as Transform3D) * Vector3(0, 0.8, 0.45)
			t.r = 1.2
		"the_still":
			var s = _spot(c, 2.0, 0.8, 2.0)
			var px = s.x
			var cu = RK.K(px, "#b87333", RK.K_METAL)
			px.cube(-0.9, -0.2, 0.0, 0.25, 0.1, 0.7, pal.brick)
			px.glow(-0.7, -0.4, 0.05, 0.2, 0.7, 0.705, Color("#ff7a2a"))
			px.cube(-0.85, -0.25, 0.25, 0.95, 0.12, 0.68, cu)
			px.cube(-0.7, -0.4, 0.95, 1.25, 0.25, 0.55, cu)
			px.cube(-0.6, -0.5, 1.25, 1.7, 0.35, 0.45, cu)
			px.cube(-0.6, 0.45, 1.65, 1.72, 0.37, 0.43, cu)
			px.cube(0.38, 0.45, 0.9, 1.7, 0.37, 0.43, cu)
			px.cube(0.15, 0.7, 0.0, 0.9, 0.12, 0.68, pal.wood_d)
			for k in 4:
				px.cube(0.13, 0.72, 0.15 + k * 0.2, 0.19 + k * 0.2, 0.1, 0.7, pal.metal)
			px.cube(0.68, 0.72, 0.2, 0.26, 0.4, 0.75, cu)
			RK.solid(px, 1.7, 1.25, 0.6, 0.0, 0.1, -0.1)
			for k in 3:
				Breakable.add(px, "bottle", Transform3D(Basis(Vector3.UP, k * 1.3).scaled(Vector3(1.5, 1.2, 1.5)), Vector3(0.75 + k * 0.1 - (0.1 if k == 2 else 0.0), 0.0, 0.85 - k * 0.3 + (0.6 if k == 2 else 0.0))), {})
			_label(px, "XXX", Vector3(0.42, 0.55, 0.69), 0.005, Color(0.9, 0.9, 0.85))
			t.pos = (s.xf as Transform3D) * Vector3(0, 1.2, 0.9)
		"brick_city":
			var s = _spot(c, 2.0, 1.6, 0.8)
			var px = s.x
			px.cube(-1.0, 1.0, 0.0, 0.015, 0.0, 1.6, Color("#4caf50"))
			for k in 30:
				var cx = -0.88 + (k % 6) * 0.35 + r.randf_range(-0.04, 0.04)
				var cz = 0.15 + (k / 6) * 0.3 + r.randf_range(-0.03, 0.03)
				if k in [14, 15, 20, 21]:
					continue
				var hh = r.randf_range(0.08, 0.5)
				var cc = Color.from_hsv(r.randf(), 0.8, 0.95)
				px.cube(cx - 0.08, cx + 0.08, 0.015, hh, cz - 0.08, cz + 0.08, cc)
				px.cube(cx - 0.05, cx + 0.05, hh, hh + 0.03, cz - 0.05, cz + 0.05, cc.lightened(0.2))
			var dino = px.at(Transform3D(Basis(Vector3.UP, 0.6), Vector3(0.0, 0.015, 0.85)))
			var gc = Color("#3d9b4a")
			dino.cube(-0.08, 0.08, 0.12, 0.3, -0.16, 0.14, gc)
			dino.cube(-0.06, 0.06, 0.28, 0.45, 0.08, 0.2, gc)
			dino.cube(-0.06, 0.06, 0.4, 0.5, 0.14, 0.32, gc)
			dino.cube(-0.035, 0.035, 0.14, 0.22, -0.36, -0.16, gc)
			for sx in [-0.08, 0.03]:
				dino.cube(sx, sx + 0.05, 0.0, 0.14, -0.06, 0.04, gc)
			dino.cube(-0.05, 0.05, 0.4, 0.42, 0.26, 0.325, Color("#f4f6f7"))
			t.pos = (s.xf as Transform3D) * Vector3(0, 0.6, 0.8)
			t.r = 1.2
		"sourdough":
			var s = _spot(c, 1.4, 0.6, 1.3)
			var px = s.x
			px.cube(-0.7, 0.7, 0.0, 0.88, 0.0, 0.6, pal.white)
			px.cube(-0.72, 0.72, 0.88, 0.92, 0.0, 0.63, pal.tile)
			RK.solid(px, 1.4, 0.92, 0.6)
			var dough = Color("#e8d9b5")
			px.cube(-0.5, -0.3, 0.92, 1.12, 0.2, 0.4, Color(0.8, 0.9, 0.95))
			px.cube(-0.56, -0.2, 1.1, 1.25, 0.14, 0.46, dough)
			px.cube(-0.3, 0.2, 0.92, 1.02, 0.1, 0.5, dough)
			px.cube(0.1, 0.5, 0.92, 0.98, 0.2, 0.62, dough)
			px.cube(0.3, 0.46, 0.5, 0.92, 0.6, 0.66, dough)
			px.cube(0.2, 0.6, 0.0, 0.05, 0.55, 0.95, dough)
			for sx in [-0.46, -0.34]:
				px.cube(sx, sx + 0.07, 1.25, 1.32, 0.3, 0.37, pal.white)
				px.cube(sx + 0.02, sx + 0.05, 1.27, 1.3, 0.37, 0.373, pal.dark)
			_label(px, "GERALD", Vector3(-0.4, 1.0, 0.405), 0.002, Color(0.2, 0.2, 0.2))
			t.pos = (s.xf as Transform3D) * Vector3(-0.2, 1.25, 0.6)
			t.r = 1.1
		# ---------------------------------------------------------------- shops
		"bank_vault":
			var s = _spot(c, 2.2, 1.6, 2.6, {"corner": true})
			var px = s.x
			var H = minf(float(s.room.h), 2.7)
			var pc = px.at(Transform3D.IDENTITY)
			pc.collide_default = true
			pc.wall_x(1.5, -1.1, 1.1, 0.0, H, 0.2, [[-0.45, 0.45, 0.0, 2.0]], pal.steel, true)
			pc.wall_z(-1.04, 0.0, 1.4, 0.0, H, 0.12, [], pal.steel, true)
			pc.wall_z(1.04, 0.0, 1.4, 0.0, H, 0.12, [], pal.steel, true)
			pc.cube(-1.1, 1.1, H, H + 0.06, 0.0, 1.6, pal.steel, true)
			# The round door, swung open.
			pc.box(Vector3(0.95, 2.0, 0.14), Vector3(0.9, 1.0, 2.0), pal.metal, Vector3(0, 70, 0), true)
			px.box(Vector3(0.5, 0.06, 0.04), Vector3(0.97, 1.1, 2.03), pal.gold, Vector3(0, 70, 0))
			px.box(Vector3(0.06, 0.5, 0.04), Vector3(0.97, 1.1, 2.03), pal.gold, Vector3(0, 70, 0))
			for k in 40:
				var cy = 0.3 + (k / 8) * 0.34
				var cx = -0.9 + (k % 8) * 0.257
				px.cube(cx - 0.11, cx + 0.11, cy, cy + 0.28, 0.0, 0.03, pal.metal)
				px.cube(cx - 0.02, cx + 0.02, cy + 0.12, cy + 0.16, 0.03, 0.04, pal.gold)
			px.cube(-0.3, 0.3, 0.0, 0.3, 0.5, 0.9, pal.steel)
			for k in 6:
				px.glow(-0.24 + (k % 3) * 0.17, -0.1 + (k % 3) * 0.17, 0.3 + (k / 3) * 0.06, 0.355 + (k / 3) * 0.06, 0.58, 0.82, Color("#ffd24a"))
			t.pos = (s.xf as Transform3D) * Vector3(0, 1.0, 0.7)
			t.r = 0.7
			t["hint_r"] = 3.0
		"pen_chain":
			var s = _spot(c, 0.9, 0.5, 1.2)
			var px = s.x
			px.cube(-0.4, 0.4, 0.0, 1.05, 0.05, 0.45, pal.wood_d)
			px.cube(-0.45, 0.45, 1.05, 1.1, 0.0, 0.5, RK.K(px, "#3a5f4a", RK.K_PLAIN))
			RK.solid(px, 0.9, 1.1, 0.5)
			px.cube(-0.05, 0.05, 1.1, 1.16, 0.2, 0.3, pal.dark)
			var ctr: Vector3 = (s.xf as Transform3D).affine_inverse() * (c.room.center() as Vector3)
			var prev = Vector3(0, 1.13, 0.3)
			for k in 60:
				var a = k * 0.55
				var rad = 0.3 + k * 0.035
				var q = Vector3(ctr.x * minf(k / 12.0, 1.0) + cos(a) * rad, 0.012 if k > 4 else 1.13 - k * 0.27, ctr.z * minf(k / 12.0, 1.0) + sin(a) * rad)
				var wq: Vector3 = (s.xf as Transform3D) * q
				if c.room.r.grow(-0.15).has_point(Vector2(wq.x, wq.z)):
					px.beam(prev, q, 0.014, pal.metal)
					prev = q
			px.cube(prev.x - 0.03, prev.x + 0.03, 0.0, 0.03, prev.z - 0.03, prev.z + 0.03, pal.gold)
			t.pos = (s.xf as Transform3D) * Vector3(0, 1.3, 0.5)
			t.r = 1.1
		"toy_robot":
			var s = _spot(c, 1.2, 0.9, 2.2)
			var px = s.x
			var tin = RK.K(px, "#c0392b", RK.K_PAINTED_METAL)
			var tin2 = RK.K(px, "#2e86c1", RK.K_PAINTED_METAL)
			for sx in [-0.3, 0.1]:
				px.cube(sx, sx + 0.2, 0.0, 0.7, 0.3, 0.55, tin2)
				px.cube(sx - 0.03, sx + 0.23, 0.0, 0.1, 0.25, 0.65, pal.dark)
			px.cube(-0.38, 0.38, 0.7, 1.5, 0.2, 0.65, tin)
			px.glow(-0.2, 0.2, 1.0, 1.3, 0.65, 0.655, Color("#ffd60a"))
			for k in 3:
				px.glow(-0.16 + k * 0.13, -0.08 + k * 0.13, 0.82, 0.9, 0.65, 0.655, [Color("#39ff88"), Color("#ff3b30"), Color("#34c7ff")][k])
			for sx in [-0.56, 0.38]:
				px.cube(sx, sx + 0.18, 0.75, 1.45, 0.32, 0.52, tin2)
				px.cube(sx + 0.02, sx + 0.16, 0.6, 0.75, 0.34, 0.5, pal.metal)
			px.cube(-0.08, 0.08, 1.5, 1.58, 0.35, 0.5, pal.metal)
			RK.solid(px, 1.1, 1.58, 0.5, 0.0, 0.2)
			var an = _anim(c, "head", (s.xf as Transform3D) * Vector3(0, 1.58, 0.42), "spin", {"speed": 1.1, "basis": (s.xf as Transform3D).basis})
			an[1].cube(-0.25, 0.25, 0.0, 0.42, -0.2, 0.2, Color("#d4d7da"))
			an[1].glow(-0.17, -0.06, 0.22, 0.32, 0.2, 0.205, Color("#ffec6b"))
			an[1].glow(0.06, 0.17, 0.22, 0.32, 0.2, 0.205, Color("#ffec6b"))
			an[1].cube(-0.12, 0.12, 0.08, 0.12, 0.2, 0.205, Color("#1c1c1c"))
			an[1].cube(-0.015, 0.015, 0.42, 0.6, -0.015, 0.015, Color("#7d8790"))
			an[1].glow(-0.04, 0.04, 0.6, 0.68, -0.04, 0.04, Color("#ff3b30"))
			an[2].finish()
			t.pos = (s.xf as Transform3D) * Vector3(0, 1.5, 0.9)
			t.r = 1.4
			t["anim"] = an[0].name
			t["anim_when"] = "near"
		"champion_poodle":
			var s = _spot(c, 1.3, 1.0, 1.9)
			var px = s.x
			px.cube(-0.5, 0.5, 0.0, 0.45, 0.1, 0.9, K_velvet(px))
			px.cube(-0.55, 0.55, 0.45, 0.5, 0.05, 0.95, pal.gold)
			RK.solid(px, 1.1, 0.5, 0.9, 0.0, 0.05)
			var fl = pal.white
			for lg in [[-0.22, 0.3], [0.14, 0.3], [-0.22, 0.7], [0.14, 0.7]]:
				px.cube(lg[0], lg[0] + 0.05, 0.5, 0.85, lg[1], lg[1] + 0.05, fl)
				px.cube(lg[0] - 0.05, lg[0] + 0.1, 0.5, 0.64, lg[1] - 0.05, lg[1] + 0.1, fl)
			px.cube(-0.2, 0.2, 0.85, 1.1, 0.25, 0.6, fl)
			px.cube(-0.1, 0.1, 0.9, 1.0, 0.6, 0.8, fl)
			px.cube(-0.035, 0.035, 0.95, 1.2, 0.2, 0.26, fl)
			px.cube(-0.1, 0.1, 1.2, 1.4, 0.12, 0.32, fl)
			px.cube(-0.05, 0.05, 1.0, 1.3, 0.76, 0.84, fl)
			px.cube(-0.13, 0.13, 1.3, 1.52, 0.68, 0.94, fl)
			px.cube(-0.16, 0.16, 1.5, 1.7, 0.66, 0.9, fl)
			px.cube(-0.05, 0.05, 1.34, 1.42, 0.94, 1.06, fl)
			px.cube(-0.025, 0.025, 1.38, 1.42, 1.06, 1.08, pal.dark)
			for sx in [-0.16, 0.11]:
				px.cube(sx, sx + 0.05, 1.2, 1.5, 0.7, 0.8, fl)
			for k in 4:
				var cx = -0.45 + k * 0.3
				px.cube(cx - 0.06, cx + 0.06, 0.32, 0.44, 0.9, 0.905, Color("#1f3a93") if k % 2 else pal.red)
				px.cube(cx - 0.02, cx + 0.02, 0.18, 0.32, 0.9, 0.905, Color("#1f3a93") if k % 2 else pal.red)
			t.pos = (s.xf as Transform3D) * Vector3(0, 1.3, 1.1)
		"navigator_burger":
			var s = _spot(c, 1.2, 1.0, 2.2)
			var px = s.x
			px.cube(-0.5, 0.5, 0.0, 0.74, 0.1, 0.9, pal.wood)
			px.cube(-0.4, 0.4, 0.74, 0.77, 0.2, 0.8, pal.white)
			RK.solid(px, 1.0, 0.77, 0.8, 0.0, 0.1)
			var y = 0.77
			px.cube(-0.3, 0.3, y, y + 0.1, 0.2, 0.8, Color("#d99a4e"))
			y += 0.1
			for k in 9:
				px.cube(-0.32, 0.32, y, y + 0.06, 0.18, 0.82, Color("#5a3320"))
				y += 0.06
				if k % 2 == 0:
					px.box(Vector3(0.66, 0.012, 0.66), Vector3(0, y + 0.006, 0.5), Color("#f5c518"), Vector3(0, 45, 0))
					y += 0.012
				if k % 3 == 1:
					px.cube(-0.34, 0.34, y, y + 0.02, 0.16, 0.84, Color("#58a83a"))
					y += 0.02
				if k % 3 == 2:
					px.cube(-0.28, 0.28, y, y + 0.025, 0.22, 0.78, Color("#d63b2a"))
					y += 0.025
			px.cube(-0.3, 0.3, y, y + 0.16, 0.2, 0.8, Color("#d99a4e"))
			px.cube(-0.22, 0.22, y + 0.16, y + 0.22, 0.28, 0.72, Color("#d99a4e"))
			RK.solid(px, 0.6, y + 0.2 - 0.77, 0.6, 0.77, 0.2)
			px.cube(-0.005, 0.005, y + 0.22, y + 0.45, 0.495, 0.505, pal.wood)
			px.cube(0.005, 0.14, y + 0.36, y + 0.45, 0.498, 0.502, pal.red)
			t.pos = (s.xf as Transform3D) * Vector3(0, 1.3, 1.1)
		"tire_throne":
			var s = _spot(c, 1.6, 1.1, 2.1)
			var px = s.x
			for k in 2:
				px.box(Vector3(0.75, 0.24, 0.75), Vector3(0, 0.12 + k * 0.25, 0.6), pal.dark, Vector3(0, k * 20.0, 0))
			for sx in [-0.6, 0.6]:
				for k in 4:
					px.box(Vector3(0.6, 0.22, 0.6), Vector3(sx, 0.11 + k * 0.23, 0.5), pal.dark, Vector3(0, k * 15.0, 0))
			for k in 3:
				px.box(Vector3(0.24, 0.72, 0.72), Vector3(0, 0.9 + k * 0.4, 0.14), pal.dark, Vector3(k * 8.0, 0, 0))
				px.box(Vector3(0.25, 0.38, 0.38), Vector3(0, 0.9 + k * 0.4, 0.14), pal.metal, Vector3(k * 8.0, 0, 0))
			RK.solid(px, 1.6, 0.9, 1.0)
			RK.solid(px, 0.4, 1.2, 0.5, 0.9)
			px.cube(-0.14, 0.14, 0.5, 0.58, 0.46, 0.74, pal.gold)
			for k in 5:
				px.cube(-0.14 + k * 0.06, -0.1 + k * 0.06, 0.58, 0.66, 0.46, 0.5, pal.gold)
			t.pos = (s.xf as Transform3D) * Vector3(0, 1.2, 1.2)
		"chick_brooder":
			var s = _spot(c, 1.5, 0.9, 1.3)
			var px = s.x
			px.cube(-0.7, 0.7, 0.0, 0.5, 0.05, 0.85, pal.wood)
			px.cube(-0.66, 0.66, 0.42, 0.51, 0.09, 0.81, Color("#d8b450"))
			RK.solid(px, 1.4, 0.5, 0.85)
			for sx in [-0.7, 0.66]:
				px.cube(sx, sx + 0.04, 0.5, 0.75, 0.05, 0.85, pal.wood)
			px.cube(-0.7, 0.7, 0.5, 0.75, 0.05, 0.09, pal.wood)
			for k in 12:
				var q = Vector3(r.randf_range(-0.55, 0.55), 0.51, r.randf_range(0.18, 0.72))
				px.cube(q.x - 0.035, q.x + 0.035, q.y, q.y + 0.06, q.z - 0.035, q.z + 0.035, Color("#f7dc6f"))
				px.cube(q.x - 0.025, q.x + 0.025, q.y + 0.05, q.y + 0.1, q.z + 0.01, q.z + 0.06, Color("#f7dc6f"))
				px.cube(q.x - 0.008, q.x + 0.008, q.y + 0.065, q.y + 0.08, q.z + 0.06, q.z + 0.075, Color("#f39c12"))
			px.cube(-0.01, 0.01, 0.9, 1.3, 0.44, 0.46, pal.dark)
			px.cube(-0.12, 0.12, 0.84, 0.9, 0.33, 0.57, pal.metal)
			px.glow(-0.09, 0.09, 0.82, 0.84, 0.36, 0.54, Color("#ff4a2a"))
			t.pos = (s.xf as Transform3D) * Vector3(0, 0.95, 0.5)
			t.r = 1.0
		"ship_bottle":
			var s = _spot(c, 2.4, 0.9, 1.7)
			var px = s.x
			px.cube(-1.1, 1.1, 0.0, 0.6, 0.1, 0.8, pal.wood_d)
			RK.solid(px, 2.2, 0.6, 0.7, 0.0, 0.1)
			var gl = Color(0.72, 0.9, 0.92)
			for sy in [0.6, 1.28]:
				px.cube(-0.9, 0.7, sy, sy + 0.02, 0.15, 0.75, gl)
			px.cube(-0.92, -0.9, 0.6, 1.3, 0.15, 0.75, gl)
			px.cube(0.7, 0.72, 0.6, 1.3, 0.15, 0.75, gl)
			px.cube(-0.9, 0.7, 0.6, 1.3, 0.15, 0.17, gl)
			px.cube(0.72, 1.05, 0.85, 1.05, 0.35, 0.55, gl)
			px.cube(1.05, 1.12, 0.87, 1.03, 0.37, 0.53, pal.wood)
			px.cube(-0.5, 0.3, 0.68, 0.82, 0.36, 0.54, pal.wood_d)
			px.cube(-0.6, -0.5, 0.74, 0.88, 0.4, 0.5, pal.wood_d)
			px.cube(0.3, 0.42, 0.74, 0.9, 0.4, 0.5, pal.wood_d)
			for mx in [-0.3, 0.05]:
				px.cube(mx - 0.01, mx + 0.01, 0.82, 1.24, 0.44, 0.46, pal.wood)
				px.cube(mx - 0.14, mx + 0.14, 0.9, 1.18, 0.455, 0.46, pal.white)
			px.cube(-0.31, -0.2, 1.2, 1.25, 0.447, 0.453, pal.dark)
			var ch = _spot(c, 0.7, 0.5, 0.6)
			ch.x.cube(-0.3, 0.3, 0.0, 0.32, 0.05, 0.45, pal.wood_d)
			ch.x.box(Vector3(0.6, 0.05, 0.4), Vector3(0, 0.44, 0.1), pal.wood_d, Vector3(-60, 0, 0))
			ch.x.glow(-0.26, 0.26, 0.32, 0.4, 0.09, 0.41, Color("#ffd24a"))
			t.pos = (s.xf as Transform3D) * Vector3(0, 1.2, 1.1)
			t.r = 1.4
		"mech_heifer":
			var s = _spot(c, 2.2, 2.2, 1.6)
			var px = s.x
			px.cube(-1.1, 1.1, 0.0, 0.25, 0.0, 2.2, pal.red)
			px.cube(-1.0, 1.0, 0.25, 0.3, 0.1, 2.1, Color("#f1c40f"))
			px.cube(-0.1, 0.1, 0.3, 0.75, 1.0, 1.2, pal.metal)
			RK.solid(px, 2.2, 0.3, 2.2)
			var an = _anim(c, "heifer", (s.xf as Transform3D) * Vector3(0, 0.75, 1.1), "buck", {"basis": (s.xf as Transform3D).basis})
			var hx = an[1]
			var hide = Color("#f4f1ea")
			hx.cube(-0.22, 0.22, 0.0, 0.42, -0.55, 0.45, hide)
			hx.cube(-0.225, 0.05, 0.1, 0.43, -0.3, 0.1, Color("#2b2b2b"))
			hx.cube(-0.15, 0.15, 0.25, 0.55, 0.45, 0.8, hide)
			hx.cube(-0.1, 0.1, 0.25, 0.4, 0.8, 0.92, Color("#f0b7b0"))
			for sx in [-0.22, 0.16]:
				hx.cube(sx, sx + 0.06, 0.55, 0.65, 0.5, 0.56, Color("#e8dcc0"))
			hx.cube(-0.12, 0.12, 0.42, 0.5, -0.2, 0.15, Color("#7b4a2a"))
			hx.cube(-0.02, 0.02, 0.2, 0.42, -0.62, -0.55, hide)
			an[2].finish()
			t.pos = (s.xf as Transform3D) * Vector3(0, 1.4, 1.1)
			t.r = 1.5
			t["hint_r"] = 3.0
			t["anim"] = an[0].name
			t["anim_when"] = "near"
		"eternal_hotdog":
			var s = _spot(c, 1.0, 0.6, 1.9)
			RK.prop("hotdog", s.x.at(Transform3D(Basis(), Vector3(0, 0, 0.05))), r, pal, {"ctx": "shop"})
			var px = s.x
			px.cube(-0.15, 0.15, 1.02, 1.03, 0.6, 0.62, pal.gold)
			px.glow(-0.1, 0.1, 1.75, 1.8, 0.2, 0.4, Color("#fff2c8"))
			px.cube(-0.01, 0.01, 1.8, float(s.room.h), 0.29, 0.31, pal.dark)
			_label(px, "SINCE 1997", Vector3(0, 0.75, 0.57), 0.0025, Color(0.95, 0.9, 0.7))
			t.pos = (s.xf as Transform3D) * Vector3(0, 1.3, 0.8)
			t.r = 1.0
		"domino_run":
			var room = c.room
			var rr: Rect2 = room.r.grow(-0.5)
			var n = 70
			for k in n:
				var u = float(k) / (n - 1)
				var q = Vector2(lerpf(rr.position.x, rr.end.x, u), rr.get_center().y + sin(u * TAU * 1.5) * minf(rr.size.y * 0.35, 1.6))
				if not room.is_free(Rect2(q.x - 0.03, q.y - 0.03, 0.06, 0.06), 0.02):
					continue
				var ang = atan2(cos(u * TAU * 1.5), 1.0)
				c.x.box(Vector3(0.012, 0.09, 0.045), Vector3(q.x, room.y + 0.045, q.y), Color("#1c1c1c") if k % 5 else Color("#f4f6f7"), Vector3(0, rad_to_deg(ang), 0), false)
			var mid = rr.get_center()
			t.pos = Vector3(mid.x, room.y + 0.5, mid.y)
			t.r = 1.4
		"almost_fixed":
			var s = _spot(c, 1.6, 0.9, 1.4)
			RK.prop("engine", s.x.at(Transform3D(Basis(), Vector3(-0.35, 0, 0.1))), r, pal)
			var px = s.x
			px.cube(0.2, 0.75, 0.0, 0.5, 0.2, 0.7, pal.steel)
			px.cube(0.22, 0.73, 0.5, 0.53, 0.22, 0.68, pal.dark)
			for k in 30:
				var qx = r.randf_range(0.25, 0.7)
				var qz = r.randf_range(0.25, 0.65)
				px.cube(qx, qx + 0.02, 0.53, 0.55, qz, qz + 0.02, pal.metal)
			_label(px, "ALMOST FIXED\nsince 1998", Vector3(0.47, 0.3, 0.705), 0.0025, Color(0.1, 0.1, 0.1))
			t.pos = (s.xf as Transform3D) * Vector3(0, 1.1, 0.9)
		"two_dollar":
			var s = _spot(c, 1.4, 1.4, 1.6)
			var px = s.x
			px.cube(-0.2, 0.2, 0.0, 1.0, 0.5, 0.9, pal.white)
			RK.solid(px, 0.4, 1.0, 0.4, 0.0, 0.5)
			px.cube(-0.05, 0.05, 1.0, 1.14, 0.65, 0.75, pal.gold)
			px.glow(-0.052, 0.052, 1.04, 1.1, 0.648, 0.752, Color("#ffe066"))
			for cn in [[-0.6, 0.15], [0.6, 0.15], [-0.6, 1.25], [0.6, 1.25]]:
				px.cube(cn[0] - 0.03, cn[0] + 0.03, 0.0, 0.9, cn[1] - 0.03, cn[1] + 0.03, pal.gold)
			px.cube(-0.6, 0.6, 0.7, 0.74, 1.24, 1.26, pal.red)
			px.cube(-0.6, 0.6, 0.7, 0.74, 0.14, 0.16, pal.red)
			px.cube(-0.61, -0.59, 0.7, 0.74, 0.15, 1.25, pal.red)
			px.cube(0.59, 0.61, 0.7, 0.74, 0.15, 1.25, pal.red)
			_label(px, "$2", Vector3(0, 0.6, 0.905), 0.008, Color(0.1, 0.1, 0.1))
			t.pos = (s.xf as Transform3D) * Vector3(0, 1.2, 0.7)
			t.r = 1.0
		"lost_found":
			var s = _spot(c, 1.8, 1.4, 1.7)
			var px = s.x
			for k in 45:
				var u = r.randf()
				var a = r.randf() * TAU
				var rad = (1.0 - u) * 0.75
				px.box(Vector3(r.randf_range(0.2, 0.42), r.randf_range(0.08, 0.16), r.randf_range(0.18, 0.34)), Vector3(cos(a) * rad, 0.06 + u * 1.15, 0.7 + sin(a) * rad * 0.8),
					Color.from_hsv(r.randf(), r.randf_range(0.3, 0.8), r.randf_range(0.5, 0.95)), Vector3(r.randf_range(-20, 20), r.randf_range(0, 180), r.randf_range(-20, 20)))
			RK.solid(px, 1.2, 0.9, 1.0, 0.0, 0.2)
			px.cube(-0.07, 0.07, 1.3, 1.33, 0.63, 0.77, pal.dark)
			for sx in [-0.1, 0.1]:
				for sz in [0.6, 0.8]:
					px.cube(sx - 0.05, sx + 0.05, 1.3, 1.34, sz - 0.05, sz + 0.05, Color("#34495e"))
			px.glow(-0.01, 0.01, 1.33, 1.35, 0.69, 0.71, Color("#ff3b30"))
			t.pos = (s.xf as Transform3D) * Vector3(0, 1.5, 0.7)
			t.r = 1.2
		"lamp_unit":
			var s = _spot(c, 2.2, 1.6, 2.2)
			var px = s.x
			var pc = px.at(Transform3D.IDENTITY)
			pc.collide_default = true
			pc.wall_z(-1.04, 0.0, 1.5, 0.0, 2.3, 0.1, [], pal.steel, true)
			pc.wall_z(1.04, 0.0, 1.5, 0.0, 2.3, 0.1, [], pal.steel, true)
			pc.cube(-1.1, 1.1, 2.3, 2.38, 0.0, 1.6, pal.steel, true)
			px.cube(-1.0, 1.0, 2.1, 2.3, 1.45, 1.55, Color("#e67e22"))
			for k in 12:
				var cx = -0.8 + (k % 4) * 0.53
				var cz = 0.25 + (k / 4) * 0.42
				var base_h = [0.0, 0.45, 0.8][k % 3]
				if base_h > 0.0:
					px.cube(cx - 0.18, cx + 0.18, 0.0, base_h, cz - 0.16, cz + 0.16, pal.card)
				Breakable.add(px, "lamp", Transform3D(Basis(), Vector3(cx, base_h, cz)), {"ctx": "shop", "color": Color(Breakable.CERAMIC[k % 7])})
				px.glow(cx - 0.06, cx + 0.06, base_h + 0.27, base_h + 0.37, cz - 0.06, cz + 0.06, Color("#ffe6a8"))
			t.pos = (s.xf as Transform3D) * Vector3(0, 1.1, 0.8)
			t.r = 1.0
		"claims_wall":
			var s = _spot(c, 2.4, 0.1, 2.2, {"flat": true, "from": 0.7})
			var px = s.x
			for k in 10:
				var cx = -0.96 + (k % 5) * 0.48
				var cy = 1.15 + (k / 5) * 0.55
				px.cube(cx - 0.2, cx + 0.2, cy - 0.22, cy + 0.22, 0.0, 0.025, pal.dark)
				px.cube(cx - 0.17, cx + 0.17, cy - 0.12, cy + 0.19, 0.025, 0.03, Color.from_hsv(r.randf(), 0.25, 0.85))
				px.cube(cx - 0.17, cx + 0.17, cy - 0.19, cy - 0.13, 0.025, 0.03, pal.white)
				px.cube(cx - 0.035, cx + 0.035, cy + 0.02, cy + 0.035, 0.03, 0.034, pal.dark)
				px.cube(cx - 0.012, cx + 0.012, cy - 0.005, cy + 0.06, 0.03, 0.034, pal.dark)
			t.pos = (s.xf as Transform3D) * Vector3(0, 1.4, 0.7)
			t.r = 1.4
		"big_ear":
			var s = _spot(c, 1.2, 0.8, 2.1)
			var px = s.x
			var skin = Color("#f0b7a0")
			px.cube(-0.3, 0.3, 0.0, 0.3, 0.15, 0.65, pal.white)
			px.cube(-0.5, 0.5, 0.3, 2.0, 0.3, 0.5, skin)
			px.cube(-0.4, 0.4, 0.5, 1.8, 0.5, 0.56, skin.darkened(0.12))
			px.cube(-0.5, -0.35, 0.3, 2.0, 0.5, 0.62, skin)
			px.cube(-0.5, 0.5, 1.85, 2.0, 0.5, 0.62, skin)
			px.cube(0.3, 0.5, 0.9, 2.0, 0.5, 0.6, skin)
			px.cube(-0.2, 0.3, 0.3, 0.75, 0.5, 0.66, skin)
			px.cube(-0.1, 0.12, 1.0, 1.3, 0.56, 0.565, Color("#3a2020"))
			px.cube(-0.06, 0.06, 0.78, 0.98, 0.56, 0.58, Color("#7b4a2a"))
			RK.solid(px, 1.0, 2.0, 0.5, 0.0, 0.15)
			t.pos = (s.xf as Transform3D) * Vector3(0, 1.15, 0.85)
			t.r = 0.8
		"backpack_king":
			var s = _spot(c, 1.2, 0.9, 2.1)
			var px = s.x
			px.cube(-0.4, 0.4, 0.0, 0.2, 0.1, 0.8, K_velvet(px))
			px.cube(-0.14, 0.14, 0.2, 1.0, 0.36, 0.54, pal.white)
			px.cube(-0.2, 0.2, 1.0, 1.55, 0.34, 0.56, pal.white)
			px.cube(-0.1, 0.1, 1.55, 1.8, 0.36, 0.54, pal.white)
			px.cube(-0.12, 0.12, 1.8, 1.86, 0.34, 0.56, pal.gold)
			for k in 5:
				px.cube(-0.12 + k * 0.05, -0.09 + k * 0.05, 1.86, 1.94, 0.34, 0.37, pal.gold)
			for k in 14:
				var a = k * TAU / 7.0
				var yy = 0.75 + (k / 7) * 0.5 + (k % 2) * 0.1
				px.box(Vector3(0.26, 0.34, 0.16), Vector3(cos(a) * 0.3, yy, 0.45 + sin(a) * 0.24), Color.from_hsv(k * 0.071, 0.7, 0.85), Vector3(0, -rad_to_deg(a) + 90.0, 0))
			RK.solid(px, 0.9, 1.9, 0.8, 0.0, 0.05)
			t.pos = (s.xf as Transform3D) * Vector3(0, 1.4, 1.0)
		"sombrero_lobster":
			var s = _spot(c, 1.8, 0.6, 1.7)
			var px = s.x
			px.cube(-0.9, 0.9, 0.0, 0.8, 0.0, 0.6, pal.wood_d)
			px.glow(-0.86, 0.86, 0.8, 1.5, 0.03, 0.52, Color("#2f9ec4"))
			px.cube(-0.9, 0.9, 1.5, 1.6, 0.0, 0.6, pal.wood_d)
			RK.solid(px, 1.8, 1.6, 0.6)
			var lob = Color("#e0452a")
			px.glow(-0.2, 0.15, 0.86, 0.96, 0.52, 0.53, lob)
			px.glow(0.15, 0.3, 0.88, 0.94, 0.52, 0.53, lob)
			px.glow(-0.34, -0.2, 0.92, 1.04, 0.52, 0.53, lob)
			px.glow(-0.4, -0.3, 1.02, 1.12, 0.52, 0.53, lob)
			px.glow(-0.24, -0.14, 0.96, 1.08, 0.52, 0.53, lob)
			px.glow(-0.27, 0.03, 0.96, 0.985, 0.53, 0.54, Color("#e8c36a"))
			px.glow(-0.19, -0.05, 0.985, 1.08, 0.53, 0.54, Color("#e8c36a"))
			px.glow(-0.19, -0.05, 1.0, 1.02, 0.54, 0.545, Color("#c0392b"))
			for k in 5:
				px.glow(0.5 + k * 0.05, 0.52 + k * 0.05, 0.9 + k * 0.1, 0.92 + k * 0.1, 0.52, 0.53, Color("#eaf6ff"))
			t.pos = (s.xf as Transform3D) * Vector3(-0.1, 1.1, 0.95)
			t.r = 1.0
		_:
			# The second batch (town_finds_in.gd).
			if load(MORE_PATH).build(id, c, t):
				return t
			# Unknown id: a pedestal with a question mark, so it can still be found.
			var s = _spot(c, 0.6, 0.6, 1.2)
			s.x.cube(-0.2, 0.2, 0.0, 0.9, 0.1, 0.5, pal.white)
			s.x.glow(-0.06, 0.06, 0.9, 1.05, 0.24, 0.36, Color("#ffd86b"))
			t.pos = (s.xf as Transform3D) * Vector3(0, 1.1, 0.3)
	return t


static func K_velvet(px) -> Color:
	return RK.K(px, "#6b1f2a", RK.K_FABRIC)

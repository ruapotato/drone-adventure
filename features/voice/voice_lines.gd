extends RefCounted
## Spoken lines that live in code rather than in a data file, and the rules
## shared by the game (voice.gd) and the line export (tools/voice/export_lines.gd):
## which speaker a line belongs to and how a line gets its file name.
##
## A voice file is res://voice/<speaker>/<id>.ogg, where
##   id = first 12 hex digits of md5("<speaker>|<text>")
## and <text> is the line exactly as shown, without a leading "(radio)".
## Change a line's words and it gets a new id: re-run the export and
## tools/voice/generate.py (its header says how).

const NARRATOR := "narrator"
const COACH := "coach"

## Speakers heard under more than one id.
const ALIASES := {"": "narrator", "cap_mayor": "mayor"}

## Speakers that are always heard over the radio.
const ALWAYS_RADIO := ["dispatch", "swarm", "jinx", "above"]

## Names shown in "Name: line" messages that are not a character's full name
## (boss barks say "Skids:", the story's cast list says "Deputy Skids Malloy").
const SHORT_NAMES := {"Skids": "skids"}

## The Candy City's one-off Glonk (features/candy_city/finds_*.gd: "Vex",
## "Daub"...) have a line or three each, so they borrow the voice of a Glonk
## with a speaking part: name on the message -> the speaker whose voice it is.
const BIT_PARTS := {
	"Vex": "wim", "Daub": "fudd", "Agent Hush": "dot", "The Queue": "glorp", "Umm": "nib",
	"Brill": "zeep", "Fenn": "zib", "Crumble": "glorp", "Flan": "zeep", "Librarian Shh": "dot",
	"Miss Plink": "quarka", "The Statue": "fudd", "The intern": "moop",
}

## Flight training: what the coach says when a lesson starts (the card shows
## the same advice with live numbers and the key hints).
const TRAINING := {
	"hover": "Ease the throttle up until you float, then hold steady for three seconds. A hover is about three-quarters throttle.",
	"yaw": "Yaw swings your nose left and right. Turn until you're looking at the gold beacon.",
	"marker": "Tip forward a little and fly to the gold beacon. Small stick moves. A whoop is light and quick.",
	"land": "Line up over the blue pad just ahead, ease the throttle down and settle onto it. Bounced off? Just hop back on.",
	"hoops": "Lift off and thread the hoops. The gold one is next. Missed? Circle back. There's no clock.",
	"aim": "Hold aim and the drone hovers by itself, so you can line up a shot. Hold it for three seconds.",
	"shoot": "Keep holding aim. Put the crosshair on a balloon and fire.",
	"crystal": "Crystals are the valley's money. Fly straight into this one to pick it up.",
	"battery": "Flying and shooting drain the battery, and crashes cost power too. Land anywhere and it recharges fast. Land now and watch it fill.",
}
## Training messages with a number in them (the rest are read out of
## training.gd by the export).
const TRAINING_EXTRA := [
	"All 4 hoops! You're flying.",
	"Welcome back. Picking up at lesson 2.", "Welcome back. Picking up at lesson 3.",
	"Welcome back. Picking up at lesson 4.", "Welcome back. Picking up at lesson 5.",
	"Welcome back. Picking up at lesson 6.", "Welcome back. Picking up at lesson 7.",
	"Welcome back. Picking up at lesson 8.", "Welcome back. Picking up at lesson 9.",
]

## The sheriff's dispatcher (features/wanted: wanted.gd _set_stars, road_unit.gd).
const DISPATCH := [
	"Reports of a drone nuisance. Deputies, take a look.",
	"Authorise the net launchers. Gently, folks.",
	"Rolling out the signal-jammer truck. Expect fuzz.",
	"Launching the interceptor. Yes, the big one.",
	"Sheriff's chopper is up. Somebody call the Sutherlin Sun.",
	"Deputies on scene.",
]

## The pad's job givers (features/missions/missions.gd): role -> speaker.
const GIVER_SPEAKER := {"parcel": "kim", "race": "ray", "fragile": "pell"}
## Their lines that are the same every time (said as a HUD message).
const GIVER_FIXED := {
	"ray": ["Eyes on the gates!", "Deliver that package first, then come race."],
	"kim": ["Fine, I'll find another pilot.", "One job at a time - finish that delivery first.", "You're mid-race! Come back after."],
	"pell": ["Fine, I'll find another pilot.", "One job at a time - finish that delivery first.", "You're mid-race! Come back after."],
}

## What a freed captive calls out (features/hive/hive_captives.gd).
const CAPTIVE_THANKS := "Thank you!"
const CAPTIVE_HELP := "Help!"


static func canon(speaker: String) -> String:
	if speaker.begins_with("ret_"):
		speaker = speaker.substr(4)
	return str(ALIASES.get(speaker, speaker))


## The text a line is filed under: as shown, minus the radio marker.
static func clean(text: String) -> String:
	text = text.strip_edges()
	if text.begins_with("(radio)"):
		text = text.substr(7).strip_edges()
	return text


static func line_id(speaker: String, text: String) -> String:
	return (canon(speaker) + "|" + clean(text)).md5_text().substr(0, 12)


## What is actually SAID in the rest of a "Name: ..." message:
##   Harold: HRAH!   (Swatted! Stay just out of arm's reach.)   -> HRAH!
##   Librarian Shh: "...Acceptable." She has stamped your card. -> ...Acceptable.
##   Jinx: Bye-eee!                                              -> Bye-eee!
static func bark_text(rest: String) -> String:
	rest = rest.strip_edges()
	if rest.begins_with("\""):
		var q = rest.find("\"", 1)
		if q > 1:
			return rest.substr(1, q - 1)
	var cut = rest.find("   (")
	if cut > 0:
		return rest.substr(0, cut).strip_edges()
	return rest


# --- Job givers: the spoken version of a message full of numbers ----------------

static func giver_waiting(dest: String) -> String:
	return "Still waiting on that delivery to %s! Talk to me again to cancel it." % dest


static func giver_job(role: String, dest: String) -> String:
	if role == "fragile":
		return "Urgent medicine for %s. It's fragile, and it can't be late. Hover over the plate to hook it on." % dest
	return "Parcel for %s. Don't bash it about. Hover over the plate to hook it on." % dest


static func giver_course(course_name: String, blurb: String) -> String:
	return "%s. %s I've marked the start gate. Talk to me again for another course." % [course_name, blurb]

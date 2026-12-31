extends Node
## Global settings and the match setup shared by the menus and the game.

const W := 640.0
const H := 360.0
const TILE := 20.0
const COLS := 32
const ROWS := 18

enum { OFF, HUMAN, BOT }

const COLORS := [Color("2ec4b6"), Color("ff9f1c"), Color("9b5de5"), Color("f15bb5")]
const COLOR_NAMES := ["Teal", "Amber", "Violet", "Rose"]

const MODES := [
	{"name": "Last Puff Standing", "unit": "lives", "goals": [3, 5, 10],
		"help": "Everyone has a few lives. Be the last one left."},
	{"name": "Stomp Race", "unit": "stomps", "goals": [5, 10, 20],
		"help": "First to reach the stomp target wins."},
	{"name": "Gem Grab", "unit": "gems", "goals": [10, 20, 30],
		"help": "Collect gems. Getting stomped scatters three of yours."},
	{"name": "Time Attack", "unit": "seconds", "goals": [60, 120, 180],
		"help": "Most stomps when the clock runs out."},
]

## Input devices a local human can use. -1 means "anything" (online play).
const DEVICES := ["WASD", "Arrows", "IJKL", "Gamepad 1", "Gamepad 2", "Gamepad 3", "Gamepad 4"]
const DEVICE_HELP := [
	"A/D move, W jump, S down, F throws seeds",
	"Arrows move, Up jump, / or Shift throws seeds",
	"J/L move, I jump, K down, O throws seeds",
	"Stick or d-pad, A jump, X throw", "Stick or d-pad, A jump, X throw",
	"Stick or d-pad, A jump, X throw", "Stick or d-pad, A jump, X throw",
]

var slots: Array = [
	{"kind": HUMAN, "dev": 0, "name": "Teal", "peer": 0},
	{"kind": BOT, "dev": 0, "name": "Amber", "peer": 0},
	{"kind": BOT, "dev": 0, "name": "Violet", "peer": 0},
	{"kind": OFF, "dev": 0, "name": "Rose", "peer": 0},
]
var arena := 0
var mode := 0
var goal := 1
## How clever the computer players are: 0 easy, 1 normal, 2 hard.
var difficulty := 1
const DIFFICULTIES := ["Easy", "Normal", "Hard"]
const DIFFICULTY_HELP := [
	"Computer players dawdle, hesitate and never see you coming.",
	"Computer players find their way around and dodge some of the time.",
	"Computer players plan routes, lead their jumps and bump you off blocks.",
]
var player_name := "Puff"
var server_url := ""
var sfx_on := true
var music_on := true
## Test hook: human slots are driven by the bot brain.
var autoplay := false

const SAVE := "user://settings.cfg"


func _ready() -> void:
	var c := ConfigFile.new()
	if c.load(SAVE) != OK:
		return
	player_name = clean_name(str(c.get_value("s", "name", player_name)))
	server_url = str(c.get_value("s", "server", "")).substr(0, 200)
	sfx_on = bool(c.get_value("s", "sfx", true))
	music_on = bool(c.get_value("s", "music", true))
	arena = clampi(int(c.get_value("s", "arena", 0)), 0, Arenas.LIST.size() - 1)
	mode = clampi(int(c.get_value("s", "mode", 0)), 0, MODES.size() - 1)
	goal = clampi(int(c.get_value("s", "goal", 1)), 0, 2)
	difficulty = clampi(int(c.get_value("s", "difficulty", 1)), 0, 2)


func save() -> void:
	if autoplay:
		return   # test runs leave the player's settings alone
	var c := ConfigFile.new()
	c.set_value("s", "name", player_name)
	c.set_value("s", "server", server_url)
	c.set_value("s", "sfx", sfx_on)
	c.set_value("s", "music", music_on)
	c.set_value("s", "arena", arena)
	c.set_value("s", "mode", mode)
	c.set_value("s", "goal", goal)
	c.set_value("s", "difficulty", difficulty)
	c.save(SAVE)


static func clean_name(s: String) -> String:
	var out := ""
	for ch in s.strip_edges():
		var u := ch.unicode_at(0)
		if u >= 32 and u != 127 and ch != "<" and ch != ">":
			out += ch
	out = out.substr(0, 12)
	return out if out != "" else "Puff"


## The settings a match is started with. `use_slots` is the slot list.
func match_config(use_slots: Array) -> Dictionary:
	var s := []
	for sl in use_slots:
		s.append({"kind": sl.kind, "dev": sl.dev, "name": sl.name, "peer": sl.peer})
	return {"arena": arena, "mode": mode, "goal": int(MODES[mode].goals[goal]), "skill": difficulty, "slots": s}


## Makes a match config that came from somewhere else safe to use.
## Returns an empty dictionary when it is not usable.
func sanitize_match(d) -> Dictionary:
	if not (d is Dictionary) or not (d.get("slots") is Array) or d.slots.size() != 4:
		return {}
	var out := {
		"arena": clampi(int(d.get("arena", 0)), 0, Arenas.LIST.size() - 1),
		"mode": clampi(int(d.get("mode", 0)), 0, MODES.size() - 1),
		"goal": clampi(int(d.get("goal", 5)), 1, 600),
		"skill": clampi(int(d.get("skill", 1)), 0, 2),
		"slots": [],
	}
	var active := 0
	for sl in d.slots:
		if not (sl is Dictionary):
			return {}
		var k := clampi(int(sl.get("kind", OFF)), OFF, BOT)
		if k != OFF:
			active += 1
		out.slots.append({"kind": k, "dev": -1, "peer": int(sl.get("peer", 0)),
			"name": clean_name(str(sl.get("name", "Puff")))})
	return out if active >= 2 else {}

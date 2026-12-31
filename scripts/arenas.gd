class_name Arenas
extends RefCounted
## Arena layouts. Each arena is 32 x 18 tiles and mirrored left to right:
## only the left half (16 characters a row) is written down.
##
##   .  empty        #  solid          =  one-way platform
##   ^  thorns       o  bounce pad     ?  prize crate
##   x  crumble      ~  ice            s  spawn point
##
## The screen wraps on all four sides.

const EMPTY := 46
const SOLID := 35
const ONEWAY := 61
const THORN := 94
const BOUNCE := 111
const CRATE := 63
const USED := 117
const CRUMBLE := 120
const ICE := 126
const SPAWN := 115

## Colours and mood of an arena. `glow` lights the sky, the tile tops and the
## air; `amb` picks what floats around: fireflies, snow, embers, motes or rain.
const THEMES := {
	"moss": {"sky_a": Color("0d1b33"), "sky_b": Color("2f6f72"), "tile": Color("4d4136"),
		"top": Color("8fdc4f"), "dark": Color("2b221c"), "deco": Color("163a44"), "glow": Color("b6ff7a"),
		"orb": Vector2(0.76, 0.24), "stars": 1.0, "aurora": 0.35, "haze": 0.45, "amb": "fireflies", "style": 0, "tuft": true},
	"frost": {"sky_a": Color("0e1440"), "sky_b": Color("3f6fb8"), "tile": Color("5d74a8"),
		"top": Color("f2fbff"), "dark": Color("3a4a7c"), "deco": Color("3f5fa8"), "glow": Color("9be8ff"),
		"orb": Vector2(0.25, 0.22), "stars": 1.0, "aurora": 0.6, "haze": 0.35, "amb": "snow", "style": 1, "tuft": false},
	"ember": {"sky_a": Color("12070f"), "sky_b": Color("8a2a1e"), "tile": Color("3f3038"),
		"top": Color("ff7a2e"), "dark": Color("21161c"), "deco": Color("3a1418"), "glow": Color("ffb347"),
		"orb": Vector2(0.5, 0.62), "stars": 0.3, "aurora": 0.25, "haze": 0.7, "amb": "embers", "style": 2, "tuft": false},
	"cloud": {"sky_a": Color("1f4fb0"), "sky_b": Color("f09a7a"), "tile": Color("aebfe2"),
		"top": Color("ffffff"), "dark": Color("5a6fa8"), "deco": Color("c8708a"), "glow": Color("ffe2a8"),
		"orb": Vector2(0.7, 0.3), "stars": 0.0, "aurora": 0.5, "haze": 0.6, "amb": "motes", "style": 3, "tuft": false},
	"ruin": {"sky_a": Color("2a1c4d"), "sky_b": Color("f08a4b"), "tile": Color("a37e52"),
		"top": Color("f0d49a"), "dark": Color("6b4e30"), "deco": Color("7a3f5a"), "glow": Color("ffd38a"),
		"orb": Vector2(0.3, 0.5), "stars": 0.6, "aurora": 0.3, "haze": 0.55, "amb": "motes", "style": 4, "tuft": true},
	"neon": {"sky_a": Color("05061a"), "sky_b": Color("2a1560"), "tile": Color("1d2150"),
		"top": Color("2ff3e0"), "dark": Color("0f1130"), "deco": Color("3a1f8a"), "glow": Color("ff4fd8"),
		"orb": Vector2(0.5, 0.3), "stars": 1.0, "aurora": 0.8, "haze": 0.35, "amb": "rain", "style": 5, "tuft": false},
}

const LIST := [
	{"name": "Mossy Hollow", "theme": "moss", "rows": [
		"................",
		"................",
		"................",
		".....s..........",
		"...=====......?.",
		"................",
		"................",
		"####.......=====",
		"................",
		"................",
		".......s......xx",
		".....#####......",
		"................",
		"................",
		"==...........?..",
		"..........s.....",
		"................",
		"########..######"]},
	{"name": "Frostbite Ledge", "theme": "frost", "rows": [
		"................",
		"................",
		"..s.............",
		"~~~~~.....?.....",
		"................",
		"................",
		"........~~~~~...",
		"................",
		"...s............",
		"..====.........x",
		"...............x",
		"............s...",
		"~~~......~~~~~~~",
		"................",
		"......?.........",
		"................",
		".........s.^^...",
		"~~~~~~~~~~~~~..."]},
	{"name": "Ember Works", "theme": "ember", "rows": [
		"................",
		"................",
		"................",
		"....s.......?...",
		"..#####.........",
		"................",
		"...........=====",
		"................",
		".s..............",
		"####....xx......",
		"................",
		"..............s.",
		".....?......####",
		"................",
		"................",
		"..s......^^.....",
		"#####o..####....",
		"#####...####...."]},
	{"name": "Cloud Nine", "theme": "cloud", "rows": [
		"................",
		"................",
		"......s.........",
		"....=====.......",
		"..............?.",
		"................",
		"==.........=====",
		"................",
		".......s........",
		".....=====......",
		"................",
		"..............?.",
		"===.............",
		"............s...",
		"..........======",
		"................",
		"....o...........",
		"..=====........."]},
	{"name": "Sunken Ruin", "theme": "ruin", "rows": [
		"................",
		"................",
		"................",
		"s...............",
		"###......x?x....",
		"................",
		"................",
		".......s........",
		".....####......#",
		"...............#",
		"..............s.",
		"##...........###",
		"................",
		"........?.......",
		"................",
		"...s............",
		"..###.....^.....",
		"#####..#########"]},
	{"name": "Neon Yard", "theme": "neon", "rows": [
		"................",
		"................",
		"...s............",
		"..===.......?...",
		"................",
		".........xxxx...",
		"................",
		"#...............",
		"#....s..........",
		"#..=====......o#",
		"................",
		"..........s.....",
		".........####...",
		"...?............",
		"................",
		"................",
		".s..............",
		"######....######"]},
]


static func _row(half: String) -> String:
	return half + half.reverse()


## The tile grid of an arena, spawn markers removed.
static func tiles(i: int) -> PackedByteArray:
	var out := PackedByteArray()
	out.resize(Cfg.COLS * Cfg.ROWS)
	var rows: Array = LIST[i].rows
	for y in Cfg.ROWS:
		var r := _row(rows[y])
		for x in Cfg.COLS:
			var c := r.unicode_at(x)
			out[y * Cfg.COLS + x] = EMPTY if c == SPAWN else c
	return out


## Spawn points as feet positions in pixels.
static func spawns(i: int) -> Array:
	var out := []
	var rows: Array = LIST[i].rows
	for y in Cfg.ROWS:
		var r := _row(rows[y])
		for x in Cfg.COLS:
			if r.unicode_at(x) == SPAWN:
				out.append(Vector2(x * Cfg.TILE + Cfg.TILE * 0.5, (y + 1) * Cfg.TILE))
	return out


## Returns a list of problems found in the arena data (empty when fine).
static func check() -> Array:
	var bad := []
	for a in LIST:
		if a.rows.size() != Cfg.ROWS:
			bad.append("%s: %d rows" % [a.name, a.rows.size()])
		for r in a.rows:
			if r.length() != Cfg.COLS / 2:
				bad.append("%s: row '%s' is %d wide" % [a.name, r, r.length()])
		if not THEMES.has(a.theme):
			bad.append("%s: unknown theme" % a.name)
	for i in LIST.size():
		if bad.is_empty() and spawns(i).size() < 4:
			bad.append("%s: fewer than 4 spawns" % LIST[i].name)
	return bad

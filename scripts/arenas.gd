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

const THEMES := {
	"moss": {"sky_a": Color("1b2a4a"), "sky_b": Color("3f6b6e"), "tile": Color("5a4a3a"),
		"top": Color("7fc24a"), "dark": Color("3b2f26"), "deco": Color("2a4a55")},
	"frost": {"sky_a": Color("27346b"), "sky_b": Color("8fb8e0"), "tile": Color("6f86b5"),
		"top": Color("e8f4ff"), "dark": Color("46598a"), "deco": Color("5a79b8")},
	"ember": {"sky_a": Color("1a0f1f"), "sky_b": Color("7a2e2a"), "tile": Color("4a3a44"),
		"top": Color("ff8a3c"), "dark": Color("2a1f28"), "deco": Color("45202a")},
	"cloud": {"sky_a": Color("4a7fd0"), "sky_b": Color("bfe6ff"), "tile": Color("d9e4f2"),
		"top": Color("ffffff"), "dark": Color("9fb3cf"), "deco": Color("e9f5ff")},
	"ruin": {"sky_a": Color("3a2a55"), "sky_b": Color("e0a060"), "tile": Color("b08a5a"),
		"top": Color("e6c88a"), "dark": Color("7a5c3a"), "deco": Color("8a5a66")},
	"neon": {"sky_a": Color("0a0a1e"), "sky_b": Color("231a4a"), "tile": Color("2a2f5a"),
		"top": Color("3df5d0"), "dark": Color("171a38"), "deco": Color("3a2a7a")},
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

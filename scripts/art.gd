class_name Art
extends RefCounted
## Everything on screen is drawn in code. This file holds the shared pieces:
## the puff character, pick-up icons, the tile grid and the menu theme.

const INK := Color("0e1230")


static func font() -> Font:
	return ThemeDB.fallback_font


static func text(ci: CanvasItem, pos: Vector2, s: String, size := 10, col := Color.WHITE,
		align := HORIZONTAL_ALIGNMENT_LEFT, width := -1.0) -> void:
	ci.draw_string_outline(font(), pos, s, align, width, size, 3, Color(INK, 0.75 * col.a))
	ci.draw_string(font(), pos, s, align, width, size, col)


static func gradient(ci: CanvasItem, r: Rect2, top: Color, bottom: Color) -> void:
	ci.draw_polygon(
		PackedVector2Array([r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)]),
		PackedColorArray([top, top, bottom, bottom]))


## Draws a puff with its feet at `pos`.
## squash: springy, above 0 is flat and wide; blink: eyes closed; look: where
## the eyes point; topper: what grows on its head (0 sprout, 1 tuft, 2 antenna,
## 3 bow); mood: 0 calm, 1 delighted, 2 scared; rot: body turn in radians.
static func puff(ci: CanvasItem, pos: Vector2, col: Color, facing := 1, walk := 0.0, vy := 0.0,
		ground := true, hat := false, feather := false, alpha := 1.0, size := 1.0, squash := 0.0,
		blink := false, look := Vector2.ZERO, topper := 0, mood := 0, rot := 0.0) -> void:
	var c := Color(col, alpha)
	var dark := Color(col.darkened(0.45), alpha)
	var stretch := clampf(absf(vy) / 800.0, 0.0, 0.26) if not ground else 0.0
	var sx := maxf(0.4, 1.0 - stretch * 0.6 + squash * 0.32)
	var sy := maxf(0.2, 1.0 + stretch - squash * 0.3)
	var sc := Vector2(sx, sy) * size

	# feet: they step on the ground and pedal in the air
	var swing := sin(walk) * 2.4 if ground else sin(walk * 0.5 + vy * 0.01) * 1.8 + 1.0
	var lift := absf(cos(walk)) * 1.2 if ground else 0.0
	ci.draw_set_transform(pos, 0.0, Vector2(size, size))
	if rot == 0.0:
		ci.draw_circle(Vector2(-3.6 + swing, -1.7 - lift), 2.7, dark, true, -1.0, true)
		ci.draw_circle(Vector2(3.6 - swing, -1.7 - (1.2 - lift if ground else 0.0)), 2.7, dark, true, -1.0, true)

	# body, drawn around its middle so squashing keeps the feet on the floor
	ci.draw_set_transform(pos + Vector2(0, -8.6 * sy * size), rot, sc)
	if feather:
		var wing := Color(1, 1, 1, 0.9 * alpha)
		var fx := -facing * 6.5
		var flap := sin(walk * 0.7) * 1.5 if ground else -3.0
		ci.draw_colored_polygon(PackedVector2Array([Vector2(fx, -1), Vector2(fx - facing * 7.0, -5 + flap),
			Vector2(fx - facing * 5.5, -1 + flap * 0.5), Vector2(fx - facing * 4.0, 2)]), wing)
	ci.draw_circle(Vector2.ZERO, 7.7, dark, true, -1.0, true)
	ci.draw_circle(Vector2(-0.3, -0.5), 7.0, c, true, -1.0, true)
	ci.draw_circle(Vector2(0.6, 2.6), 4.6, Color(col.darkened(0.12), 0.5 * alpha), true, -1.0, true)
	ci.draw_circle(Vector2(-1.6, -2.2), 4.6, Color(col.lightened(0.28), 0.55 * alpha), true, -1.0, true)
	ci.draw_circle(Vector2(-3.2, -4.3), 1.3, Color(1, 1, 1, 0.75 * alpha), true, -1.0, true)

	# what grows on top
	var sway := sin(walk * 0.5) * 1.2 - facing * 1.5
	var bob := clampf(vy / 300.0, -1.0, 1.5)
	var light := Color(col.lightened(0.6), alpha)
	match topper:
		1:      # a tuft of three licks
			for i in 3:
				var bx := -3.2 + i * 3.2
				var tall := 6.5 if i == 1 else 4.5
				ci.draw_colored_polygon(PackedVector2Array([Vector2(bx - 1.8, -6.4), Vector2(bx + 1.8, -6.4),
					Vector2(bx + sway * 0.6, -6.4 - tall - bob)]), Color("ffe08a", alpha) if i == 1 else light)
		2:      # an antenna with a little star
			var tip := Vector2(sway * 1.3, -13.0 - bob)
			ci.draw_line(Vector2(0, -7), tip, dark, 1.2, true)
			ci.draw_circle(tip, 2.1, Color("fff3c4", alpha), true, -1.0, true)
			ci.draw_line(tip - Vector2(3.2, 0), tip + Vector2(3.2, 0), Color(1, 1, 1, 0.8 * alpha), 0.8, true)
			ci.draw_line(tip - Vector2(0, 3.2), tip + Vector2(0, 3.2), Color(1, 1, 1, 0.8 * alpha), 0.8, true)
		3:      # a bow
			var k := Vector2(sway * 0.3, -7.6)
			ci.draw_colored_polygon(PackedVector2Array([k, k + Vector2(-5.5, -3.4 - bob), k + Vector2(-5.0, 2.2)]), light)
			ci.draw_colored_polygon(PackedVector2Array([k, k + Vector2(5.5, -3.4 - bob), k + Vector2(5.0, 2.2)]), light)
			ci.draw_circle(k, 1.5, Color(col.lightened(0.3), alpha), true, -1.0, true)
		_:      # a sprout with two leaves
			var tip := Vector2(sway, -11.5 - bob)
			ci.draw_line(Vector2(0, -7), tip, dark, 1.3, true)
			ci.draw_colored_polygon(PackedVector2Array([tip, tip + Vector2(-5.0, -2.6), tip + Vector2(-3.4, 1.4)]), light)
			ci.draw_colored_polygon(PackedVector2Array([tip, tip + Vector2(4.4, -3.0), tip + Vector2(3.4, 0.8)]),
				Color(col.lightened(0.4), alpha))

	# face
	var ex := facing * 2.1
	var ink := Color(INK, alpha)
	var pupil := Vector2(facing, 0.3) + look.limit_length(1.0) * 0.9
	for side in [-1.0, 1.0]:
		var e := Vector2(ex + side * 3.0, -1.4)
		if mood == 1 and not blink:        # eyes squeezed shut with joy
			ci.draw_arc(e + Vector2(0, 1.0), 2.2, PI + 0.35, TAU - 0.35, 8, ink, 1.3, true)
		elif blink:
			ci.draw_line(e + Vector2(-2.2, 0.4), e + Vector2(2.2, 0.4), ink, 1.2, true)
		else:
			var wide := 3.2 if mood == 2 else 2.7
			ci.draw_circle(e, wide, Color(1, 1, 1, alpha), true, -1.0, true)
			ci.draw_circle(e + pupil * (0.6 if mood == 2 else 1.0), 0.9 if mood == 2 else 1.45, ink, true, -1.0, true)
			if mood != 2:
				ci.draw_circle(e + pupil + Vector2(-0.5, -0.6), 0.5, Color(1, 1, 1, alpha), true, -1.0, true)
		ci.draw_circle(Vector2(ex + side * 5.2, 2.2), 1.3, Color(1.0, 0.45, 0.6, (0.6 if mood == 1 else 0.35) * alpha),
			true, -1.0, true)
	var mouth := Vector2(ex + facing * 0.6, 2.4)
	if mood == 1:           # a wide open grin
		ci.draw_colored_polygon(PackedVector2Array([mouth + Vector2(-2.6, 0), mouth + Vector2(2.6, 0),
			mouth + Vector2(1.6, 2.4), mouth + Vector2(-1.6, 2.4)]), ink)
		ci.draw_line(mouth + Vector2(-1.2, 2.0), mouth + Vector2(1.2, 2.0), Color(1.0, 0.5, 0.6, alpha), 1.0)
	elif mood == 2 or (not ground and vy > 120.0):
		ci.draw_circle(mouth + Vector2(0, 0.8), 1.4 if mood == 2 else 1.2, ink, true, -1.0, true)
	else:
		ci.draw_arc(mouth + Vector2(0, -0.2), 1.6, 0.35, PI - 0.35, 8, ink, 0.9, true)

	if hat:
		var steel := Color(0.86, 0.9, 0.96, alpha)
		ci.draw_colored_polygon(PackedVector2Array([Vector2(-6.6, -4.6), Vector2(6.6, -4.6), Vector2(5, -7.8),
			Vector2(-5, -7.8)]), steel)
		for i in 3:
			var bx := -4.0 + i * 4.0
			ci.draw_colored_polygon(PackedVector2Array([Vector2(bx - 2, -7.8), Vector2(bx + 2, -7.8),
				Vector2(bx, -12.8)]), steel)
		ci.draw_line(Vector2(-6.2, -4.8), Vector2(6.2, -4.8), Color(0.55, 0.6, 0.72, alpha), 1.0)
	ci.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


## A comic-book impact: a spiky burst with a word on it.
static func wham(ci: CanvasItem, pos: Vector2, word: String, col: Color, angle: float, grow: float, alpha: float) -> void:
	ci.draw_set_transform(pos, angle, Vector2(grow, grow))
	var pts := PackedVector2Array()
	for i in 20:
		var a := i * TAU / 20.0
		pts.append(Vector2(cos(a) * 1.5, sin(a)) * (17.0 if i % 2 == 0 else 11.0))
	ci.draw_colored_polygon(pts, Color(INK, 0.85 * alpha))
	var inner := PackedVector2Array()
	for v in pts:
		inner.append(v * 0.86)
	ci.draw_colored_polygon(inner, Color(col.lerp(Color.WHITE, 0.25), alpha))
	var size := 11
	var w := font().get_string_size(word, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
	ci.draw_string_outline(font(), Vector2(-w * 0.5, 4.0), word, HORIZONTAL_ALIGNMENT_LEFT, -1, size, 4, Color(INK, alpha))
	ci.draw_string(font(), Vector2(-w * 0.5, 4.0), word, HORIZONTAL_ALIGNMENT_LEFT, -1, size, Color(1, 1, 1, alpha))
	ci.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


const POWER_COLORS := [Color("ffd166"), Color("ffffff"), Color("d1dbea"), Color("7df9ff")]


## Pick-up icons: 0 seeds, 1 feather, 2 thorn cap, 3 zoom.
static func power(ci: CanvasItem, pos: Vector2, kind: int, t := 0.0) -> void:
	var p := pos + Vector2(0, sin(t * 3.5) * 2.0)
	ci.draw_circle(p, 8.5, Color(INK, 0.55), true, -1.0, true)
	ci.draw_arc(p, 8.5, 0.0, TAU, 24, Color(POWER_COLORS[kind], 0.9), 1.2, true)
	match kind:
		0:
			for o in [Vector2(-3, 1.5), Vector2(3, 2), Vector2(0, -3)]:
				ci.draw_circle(p + o, 2.7, Color("ffd166"), true, -1.0, true)
				ci.draw_circle(p + o + Vector2(-0.8, -0.8), 1.0, Color("fff3c4"), true, -1.0, true)
		1:
			ci.draw_colored_polygon(PackedVector2Array([p + Vector2(-5.5, 4), p + Vector2(-1, -6),
				p + Vector2(5.5, -5), p + Vector2(2, 3)]), Color.WHITE)
			ci.draw_line(p + Vector2(-5.5, 5), p + Vector2(4, -4), Color("9fb3cf"), 1.0, true)
		2:
			var steel := Color("d1dbea")
			ci.draw_rect(Rect2(p + Vector2(-5.5, 1.5), Vector2(11, 3.5)), steel)
			for i in 3:
				var bx := -3.7 + i * 3.7
				ci.draw_colored_polygon(PackedVector2Array([p + Vector2(bx - 1.8, 1.5), p + Vector2(bx + 1.8, 1.5),
					p + Vector2(bx, -5.5)]), steel)
		3:
			ci.draw_colored_polygon(PackedVector2Array([p + Vector2(1, -6.5), p + Vector2(-4.5, 1), p + Vector2(-1, 1),
				p + Vector2(-2, 6.5), p + Vector2(4.5, -2), p + Vector2(1, -2)]), Color("7df9ff"))


static func gem(ci: CanvasItem, pos: Vector2, t := 0.0) -> void:
	var p := pos + Vector2(0, sin(t * 3.0) * 2.0)
	var w := 5.0 * (0.55 + 0.45 * absf(cos(t * 2.2)))    # it turns
	var a := Color("ff5d8f")
	ci.draw_colored_polygon(PackedVector2Array([p + Vector2(0, -6.5), p + Vector2(w, -1), p + Vector2(0, 6.5),
		p + Vector2(-w, -1)]), a)
	ci.draw_colored_polygon(PackedVector2Array([p + Vector2(0, -6.5), p + Vector2(w, -1), p + Vector2(0, 0.5)]),
		a.lightened(0.5))
	ci.draw_colored_polygon(PackedVector2Array([p + Vector2(0, 6.5), p + Vector2(-w, -1), p + Vector2(0, 0.5)]),
		a.darkened(0.25))
	ci.draw_line(p + Vector2(-w, -1), p + Vector2(w, -1), Color(1, 1, 1, 0.6), 0.8, true)


static func _hash(x: int, y: int) -> int:
	return absi((x * 73856093) ^ (y * 19349663)) % 1000


static func _blocky(c: int) -> bool:
	return c == Arenas.SOLID or c == Arenas.ICE


static func _solid(c: int) -> bool:
	return c == Arenas.SOLID or c == Arenas.ICE or c == Arenas.CRATE or c == Arenas.USED \
		or c == Arenas.CRUMBLE or c == Arenas.BOUNCE


## A tile-sized shape with the given corners cut off (tl, tr, br, bl).
static func _chamfer(o: Vector2, s: float, cut: float, tl: bool, tr: bool, br: bool, bl: bool) -> PackedVector2Array:
	var p := PackedVector2Array()
	if tl:
		p.append(o + Vector2(0, cut))
		p.append(o + Vector2(cut, 0))
	else:
		p.append(o)
	if tr:
		p.append(o + Vector2(s - cut, 0))
		p.append(o + Vector2(s, cut))
	else:
		p.append(o + Vector2(s, 0))
	if br:
		p.append(o + Vector2(s, s - cut))
		p.append(o + Vector2(s - cut, s))
	else:
		p.append(o + Vector2(s, s))
	if bl:
		p.append(o + Vector2(cut, s))
		p.append(o + Vector2(0, s - cut))
	else:
		p.append(o + Vector2(0, s))
	return p


static func _shade(pts: PackedVector2Array, oy: float, s: float, top: Color, bottom: Color) -> PackedColorArray:
	var cols := PackedColorArray()
	for v in pts:
		cols.append(top.lerp(bottom, clampf((v.y - oy) / s, 0.0, 1.0)))
	return cols


## Draws a whole arena grid at `s` pixels a tile: soft shadows first, then
## the tiles, which join up with their neighbours.
static func grid(ci: CanvasItem, tiles: PackedByteArray, th: Dictionary, s := 20.0) -> void:
	var k := s / 20.0
	var cols := Cfg.COLS
	var rows := Cfg.ROWS
	var at := func(tx: int, ty: int) -> int:
		return tiles[posmod(ty, rows) * cols + posmod(tx, cols)]

	var shadow := Color(0, 0, 0.05, 0.22)
	for ty in rows:
		for tx in cols:
			var c: int = tiles[ty * cols + tx]
			if _solid(c):
				ci.draw_rect(Rect2(Vector2(tx, ty) * s + Vector2(3, 5) * k, Vector2(s, s)), shadow)
			elif c == Arenas.ONEWAY:
				ci.draw_rect(Rect2(Vector2(tx, ty) * s + Vector2(3, 5) * k, Vector2(s, 5 * k)), shadow)

	for ty in rows:
		for tx in cols:
			var c: int = tiles[ty * cols + tx]
			if c == Arenas.EMPTY:
				continue
			var o := Vector2(tx, ty) * s
			var up: bool = _solid(at.call(tx, ty - 1))
			var dn: bool = _solid(at.call(tx, ty + 1))
			var lf: bool = _solid(at.call(tx - 1, ty))
			var rt: bool = _solid(at.call(tx + 1, ty))
			var h := _hash(tx, ty)
			match c:
				Arenas.SOLID, Arenas.ICE:
					var ice := c == Arenas.ICE
					var body: Color = Color("8fd0ff") if ice else th.tile
					var deep: Color = Color("4f8fd0") if ice else th.dark
					var cap: Color = Color("f4fcff") if ice else th.top
					var pts := _chamfer(o, s, 4.0 * k, not up and not lf, not up and not rt, not dn and not rt,
						not dn and not lf)
					ci.draw_polygon(pts, _shade(pts, o.y, s, body.lightened(0.1), body.lerp(deep, 0.75)))
					if not ice:
						ci.draw_rect(Rect2(o + Vector2(3 + h % 11, 9 + h % 6) * k, Vector2(4, 2) * k), Color(deep, 0.55))
						ci.draw_rect(Rect2(o + Vector2(2 + h % 6, 14 + h % 3) * k, Vector2(2, 2) * k),
							Color(body.lightened(0.25), 0.5))
					else:
						ci.draw_line(o + Vector2(4, 16) * k, o + Vector2(12, 7) * k, Color(1, 1, 1, 0.55), k, true)
						ci.draw_line(o + Vector2(11, 17) * k, o + Vector2(16, 11) * k, Color(1, 1, 1, 0.35), k, true)
					if not lf:
						ci.draw_line(o + Vector2(0.5 * k, 4 * k), o + Vector2(0.5 * k, s - 4 * k), Color(1, 1, 1, 0.16), k)
					if not rt:
						ci.draw_line(o + Vector2(s - 0.5 * k, 4 * k), o + Vector2(s - 0.5 * k, s - 4 * k), Color(0, 0, 0, 0.22), k)
					if not dn:
						ci.draw_rect(Rect2(o + Vector2(2 * k if not lf else 0.0, s - 3 * k),
							Vector2(s - (2 * k if not lf else 0.0) - (2 * k if not rt else 0.0), 3 * k)), Color(deep, 0.8))
					_ornament(ci, int(th.style), o, s, k, h, up, dn, ice, th)
					if not up:
						var x0 := 3.0 * k if not lf else 0.0
						var x1 := s - (3.0 * k if not rt else 0.0)
						ci.draw_rect(Rect2(o + Vector2(x0, 0), Vector2(x1 - x0, 4.5 * k)), cap)
						ci.draw_rect(Rect2(o + Vector2(x0, 0), Vector2(x1 - x0, 1.5 * k)), cap.lightened(0.45))
						if not ice:
							ci.draw_rect(Rect2(o + Vector2(3 + h % 9, 4.5) * k, Vector2(3, 2.5) * k), cap)
							ci.draw_rect(Rect2(o + Vector2(12 + h % 4, 4.5) * k, Vector2(2, 1.5 + h % 3) * k), cap)
				Arenas.ONEWAY:
					var l: bool = at.call(tx - 1, ty) == Arenas.ONEWAY or lf
					var r: bool = at.call(tx + 1, ty) == Arenas.ONEWAY or rt
					var x0 := 0.0 if l else 1.5 * k
					var x1 := s if r else s - 1.5 * k
					ci.draw_rect(Rect2(o + Vector2(x0, 0), Vector2(x1 - x0, 5 * k)), th.top.lerp(th.dark, 0.65))
					ci.draw_rect(Rect2(o + Vector2(x0, 0), Vector2(x1 - x0, 2.2 * k)), th.top)
					ci.draw_rect(Rect2(o + Vector2(x0, 0), Vector2(x1 - x0, 0.9 * k)), th.top.lightened(0.5))
					if tx % 2 == 0:
						ci.draw_rect(Rect2(o + Vector2(9, 5) * k, Vector2(2, 3) * k), Color(th.dark, 0.85))
				Arenas.THORN:
					for i in 3:
						var bx := o.x + (1 + i * 6.3) * k
						var tipx := bx + 2.9 * k
						ci.draw_polygon(PackedVector2Array([Vector2(bx, o.y + s), Vector2(tipx, o.y + 5 * k),
							Vector2(tipx, o.y + s)]), PackedColorArray([Color("aab4d0"), Color.WHITE, Color("d8def0")]))
						ci.draw_polygon(PackedVector2Array([Vector2(tipx, o.y + s), Vector2(tipx, o.y + 5 * k),
							Vector2(bx + 5.8 * k, o.y + s)]), PackedColorArray([Color("7a86a8"), Color("c8d0e8"), Color("5a6488")]))
				Arenas.BOUNCE:
					ci.draw_rect(Rect2(o + Vector2(0, 9) * k, Vector2(s, 11 * k)), th.dark)
					ci.draw_rect(Rect2(o + Vector2(0, 9) * k, Vector2(s, 2 * k)), th.dark.lightened(0.2))
					for i in 3:
						ci.draw_line(o + Vector2(4 + i * 4, 5) * k, o + Vector2(8 + i * 4, 9) * k, Color("9aa6c8"), 1.2 * k, true)
					ci.draw_rect(Rect2(o + Vector2(0.5, 0) * k, Vector2(19, 5) * k), Color("ff3f86"))
					ci.draw_rect(Rect2(o + Vector2(0.5, 0) * k, Vector2(19, 2) * k), Color("ffb0cf"))
				Arenas.CRATE, Arenas.USED:
					var live := c == Arenas.CRATE
					var wood := Color("d79a55") if live else Color("5c4f49")
					var pts := _chamfer(o + Vector2(0.5, 0.5) * k, s - k, 3.0 * k, true, true, true, true)
					ci.draw_polygon(pts, _shade(pts, o.y, s, wood.lightened(0.15), wood.darkened(0.3)))
					ci.draw_polyline(pts + PackedVector2Array([pts[0]]), wood.darkened(0.55), 1.4 * k, true)
					if live:
						var rib := Color("2ff3e0")
						ci.draw_rect(Rect2(o + Vector2(8, 1.5) * k, Vector2(4, 17) * k), rib)
						ci.draw_rect(Rect2(o + Vector2(1.5, 8) * k, Vector2(17, 4) * k), rib)
						ci.draw_rect(Rect2(o + Vector2(8, 1.5) * k, Vector2(1.3, 17) * k), rib.lightened(0.5))
						ci.draw_rect(Rect2(o + Vector2(1.5, 8) * k, Vector2(17, 1.3) * k), rib.lightened(0.5))
						ci.draw_circle(o + Vector2(10, 10) * k, 3.4 * k, Color("f4fffd"), true, -1.0, true)
					else:
						ci.draw_line(o + Vector2(4, 4) * k, o + Vector2(16, 16) * k, wood.darkened(0.5), k, true)
						ci.draw_line(o + Vector2(16, 4) * k, o + Vector2(4, 16) * k, wood.darkened(0.5), k, true)
				Arenas.CRUMBLE:
					var clay: Color = th.tile.lerp(th.top, 0.4)
					var pts := _chamfer(o + Vector2(0.5, 0.5) * k, s - k, 2.5 * k, true, true, true, true)
					ci.draw_polygon(pts, _shade(pts, o.y, s, clay.lightened(0.15), clay.darkened(0.25)))
					ci.draw_polyline(pts + PackedVector2Array([pts[0]]), th.dark, 1.2 * k, true)
					ci.draw_polyline(PackedVector2Array([o + Vector2(4, 2) * k, o + Vector2(9, 8) * k,
						o + Vector2(6, 12) * k, o + Vector2(11, 18) * k]), th.dark, k, true)
					ci.draw_line(o + Vector2(9, 8) * k, o + Vector2(15, 6) * k, th.dark, k, true)


## What makes a block belong to its arena: vines, icicles, glowing cracks,
## cloud fluff, masonry or circuit lines.
static func _ornament(ci: CanvasItem, style: int, o: Vector2, s: float, k: float, h: int, up: bool, dn: bool,
		ice: bool, th: Dictionary) -> void:
	match style:
		0:      # forest: vines hang from the underside
			if not dn:
				for i in 2:
					var vx := (3 + (h >> i) % 14) * k
					var ln := (4 + (h >> (i + 2)) % 8) * k
					ci.draw_line(o + Vector2(vx, s - k), o + Vector2(vx + k, s + ln), th.top.darkened(0.35), 1.2 * k, true)
					ci.draw_circle(o + Vector2(vx + k, s + ln), 1.6 * k, th.top.darkened(0.1), true, -1.0, true)
					ci.draw_circle(o + Vector2(vx - k * 0.5, s + ln * 0.5), 1.3 * k, th.top.darkened(0.25), true, -1.0, true)
		1:      # ice: icicles
			if not dn:
				for i in 3:
					var ix := (1.5 + i * 6.0 + (h >> i) % 3) * k
					var ln := (3 + (h >> (i * 2)) % 8) * k
					ci.draw_polygon(PackedVector2Array([o + Vector2(ix, s - k), o + Vector2(ix + 4.0 * k, s - k),
						o + Vector2(ix + 2.0 * k, s + ln)]),
						PackedColorArray([Color("cfeaff"), Color("8fc4f0"), Color(1, 1, 1, 0.9)]))
		2:      # volcano: cracks that glow
			var hot := Color("ff8a2a")
			ci.draw_polyline(PackedVector2Array([o + Vector2(2 + h % 6, 7) * k, o + Vector2(8 + h % 4, 11) * k,
				o + Vector2(12 + h % 5, 9) * k, o + Vector2(17, 14 + h % 3) * k]), Color(hot, 0.85), 1.1 * k, true)
			if not dn and h % 2 == 0:
				ci.draw_rect(Rect2(o + Vector2(5 + h % 9, s / k - 1) * k, Vector2(2, 3 + h % 4) * k), hot)
		3:      # clouds: soft bumps on top, a grey belly
			if not up:
				for i in 3:
					ci.draw_circle(o + Vector2(3.5 + i * 6.5, 1.0) * k, (3.6 + (h >> i) % 2) * k, Color.WHITE, true, -1.0, true)
			if not dn:
				for i in 2:
					ci.draw_circle(o + Vector2(5 + i * 9, 19.0) * k, 3.2 * k, Color(th.dark, 0.9), true, -1.0, true)
		4:      # ruins: masonry joints
			var joint := Color(th.dark, 0.55)
			ci.draw_line(o + Vector2(0, 11) * k, o + Vector2(20, 11) * k, joint, k)
			ci.draw_line(o + Vector2(6 + h % 8, 5) * k, o + Vector2(6 + h % 8, 11) * k, joint, k)
			ci.draw_line(o + Vector2(3 + (h >> 2) % 12, 11) * k, o + Vector2(3 + (h >> 2) % 12, 17) * k, joint, k)
			if not up and h % 4 == 0:      # a chipped corner
				ci.draw_colored_polygon(PackedVector2Array([o + Vector2(13, 4.5) * k, o + Vector2(17, 4.5) * k,
					o + Vector2(15, 8) * k]), th.dark)
		5:      # city: circuit lines
			var a: Color = th.top if h % 2 == 0 else th.glow
			ci.draw_polyline(PackedVector2Array([o + Vector2(3, 9) * k, o + Vector2(9, 9) * k, o + Vector2(12, 13) * k,
				o + Vector2(17, 13) * k]), Color(a, 0.8), k, true)
			ci.draw_circle(o + Vector2(3, 9) * k, 1.3 * k, a, true, -1.0, true)
			ci.draw_circle(o + Vector2(17, 13) * k, 1.3 * k, a, true, -1.0, true)


static func _box(bg: Color, border: Color, bw := 1, radius := 7) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = border
	s.set_border_width_all(bw)
	s.set_corner_radius_all(radius)
	s.content_margin_left = 9
	s.content_margin_right = 9
	s.content_margin_top = 3
	s.content_margin_bottom = 3
	s.anti_aliasing = true
	return s


## A dark glass panel, also used by the in-game score bar.
static func glass(border := Color("4a58a8")) -> StyleBoxFlat:
	var s := _box(Color(0.05, 0.07, 0.2, 0.78), border, 1, 9)
	s.shadow_color = Color(0, 0, 0, 0.35)
	s.shadow_size = 5
	s.shadow_offset = Vector2(0, 2)
	return s


static func theme() -> Theme:
	var t := Theme.new()
	t.default_font_size = 11
	var accent := Color("2ff3e0")
	var normal := _box(Color(0.1, 0.13, 0.32, 0.86), Color("3f4c96"))
	normal.shadow_color = Color(0, 0, 0, 0.3)
	normal.shadow_size = 3
	normal.shadow_offset = Vector2(0, 2)
	var hover := _box(Color(0.16, 0.2, 0.46, 0.92), Color("7d8cf0"))
	hover.shadow_color = Color(0.3, 0.4, 1.0, 0.35)
	hover.shadow_size = 6
	var pressed := _box(Color("0f8f84"), accent)
	t.set_stylebox("normal", "Button", normal)
	t.set_stylebox("hover", "Button", hover)
	t.set_stylebox("pressed", "Button", pressed)
	t.set_stylebox("disabled", "Button", _box(Color(0.08, 0.1, 0.22, 0.7), Color("262d55")))
	var f := _box(Color(0.18, 0.95, 0.88, 0.1), accent, 2)
	f.shadow_color = Color(accent, 0.45)
	f.shadow_size = 7
	t.set_stylebox("focus", "Button", f)
	t.set_color("font_color", "Button", Color("e8ecff"))
	t.set_color("font_hover_color", "Button", Color.WHITE)
	t.set_color("font_focus_color", "Button", Color.WHITE)
	t.set_color("font_pressed_color", "Button", Color.WHITE)
	t.set_color("font_disabled_color", "Button", Color("56608c"))
	t.set_stylebox("normal", "LineEdit", _box(Color(0.03, 0.04, 0.14, 0.9), Color("3f4c96")))
	t.set_stylebox("read_only", "LineEdit", _box(Color(0.03, 0.04, 0.14, 0.7), Color("2c366e")))
	t.set_stylebox("focus", "LineEdit", _box(Color(0, 0, 0, 0), accent, 2))
	t.set_color("font_color", "LineEdit", Color.WHITE)
	t.set_color("font_uneditable_color", "LineEdit", Color("b8c2f0"))
	t.set_color("font_placeholder_color", "LineEdit", Color("6a739a"))
	t.set_color("font_color", "Label", Color("e8ecff"))
	t.set_color("font_shadow_color", "Label", Color(0, 0, 0.1, 0.6))
	t.set_constant("shadow_offset_x", "Label", 0)
	t.set_constant("shadow_offset_y", "Label", 1)
	t.set_stylebox("panel", "PanelContainer", glass())
	return t

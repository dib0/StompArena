class_name Art
extends RefCounted
## Everything on screen is drawn in code. This file holds the shared pieces:
## the puff character, pick-up icons, tiles and the menu theme.

const INK := Color("141a33")


static func font() -> Font:
	return ThemeDB.fallback_font


static func text(ci: CanvasItem, pos: Vector2, s: String, size := 10, col := Color.WHITE,
		align := HORIZONTAL_ALIGNMENT_LEFT, width := -1.0) -> void:
	ci.draw_string(font(), pos + Vector2(1, 1), s, align, width, size, Color(0, 0, 0, 0.55 * col.a))
	ci.draw_string(font(), pos, s, align, width, size, col)


static func gradient(ci: CanvasItem, r: Rect2, top: Color, bottom: Color) -> void:
	ci.draw_polygon(
		PackedVector2Array([r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)]),
		PackedColorArray([top, top, bottom, bottom]))


## Draws a puff with its feet at `pos`.
static func puff(ci: CanvasItem, pos: Vector2, col: Color, facing := 1, walk := 0.0, vy := 0.0,
		ground := true, hat := false, feather := false, alpha := 1.0, size := 1.0) -> void:
	var c := Color(col, alpha)
	var dark := Color(col.darkened(0.35), alpha)
	var stretch := clampf(absf(vy) / 900.0, 0.0, 0.22) if not ground else 0.0
	var sc := Vector2(1.0 - stretch * 0.6, 1.0 + stretch) * size
	# feet
	var swing := sin(walk) * 2.2 if ground else 1.5
	ci.draw_set_transform(pos, 0.0, Vector2(size, size))
	ci.draw_circle(Vector2(-3.5 + swing, -1.6), 2.6, dark)
	ci.draw_circle(Vector2(3.5 - swing, -1.6), 2.6, dark)
	# body
	ci.draw_set_transform(pos + Vector2(0, -8.5 * size), 0.0, sc)
	if feather:
		var wing := Color(1, 1, 1, 0.85 * alpha)
		var fx := -facing * 7.0
		ci.draw_colored_polygon(PackedVector2Array([Vector2(fx, -2), Vector2(fx - facing * 6.0, -6),
			Vector2(fx - facing * 4.0, 1)]), wing)
	ci.draw_circle(Vector2.ZERO, 7.5, c)
	ci.draw_circle(Vector2(-2.0, -2.5), 3.6, Color(col.lightened(0.35), 0.55 * alpha))
	ci.draw_arc(Vector2.ZERO, 7.5, 0.0, TAU, 20, dark, 1.0)
	# sprout
	var leaf := Color(col.lightened(0.55), alpha)
	ci.draw_line(Vector2(0, -7), Vector2(-facing * 1.5, -11), dark, 1.2)
	ci.draw_colored_polygon(PackedVector2Array([Vector2(-facing * 1.5, -11), Vector2(-facing * 6.0, -13.5),
		Vector2(-facing * 4.5, -9.5)]), leaf)
	# eyes
	var ex := facing * 2.2
	ci.draw_circle(Vector2(ex - 2.9, -1.5), 2.5, Color(1, 1, 1, alpha))
	ci.draw_circle(Vector2(ex + 2.9, -1.5), 2.5, Color(1, 1, 1, alpha))
	ci.draw_circle(Vector2(ex - 2.9 + facing, -1.2), 1.2, Color(INK, alpha))
	ci.draw_circle(Vector2(ex + 2.9 + facing, -1.2), 1.2, Color(INK, alpha))
	if hat:
		var steel := Color(0.82, 0.86, 0.92, alpha)
		ci.draw_colored_polygon(PackedVector2Array([Vector2(-6.5, -5), Vector2(6.5, -5), Vector2(5, -8),
			Vector2(-5, -8)]), steel)
		for i in 3:
			var bx := -4.0 + i * 4.0
			ci.draw_colored_polygon(PackedVector2Array([Vector2(bx - 2, -8), Vector2(bx + 2, -8),
				Vector2(bx, -12.5)]), steel)
	ci.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


## Pick-up icons: 0 seeds, 1 feather, 2 thorn cap, 3 zoom.
static func power(ci: CanvasItem, pos: Vector2, kind: int, t := 0.0) -> void:
	var p := pos + Vector2(0, sin(t * 4.0) * 1.5)
	ci.draw_circle(p, 8.0, Color(1, 1, 1, 0.16))
	match kind:
		0:
			for o in [Vector2(-3, 1), Vector2(3, 2), Vector2(0, -3)]:
				ci.draw_circle(p + o, 2.6, Color("ffd166"))
				ci.draw_circle(p + o + Vector2(-0.8, -0.8), 1.0, Color("fff3c4"))
		1:
			ci.draw_colored_polygon(PackedVector2Array([p + Vector2(-6, 4), p + Vector2(-1, -6),
				p + Vector2(6, -5), p + Vector2(2, 3)]), Color.WHITE)
			ci.draw_line(p + Vector2(-6, 5), p + Vector2(4, -4), Color("9fb3cf"), 1.0)
		2:
			var steel := Color("d1dbea")
			ci.draw_rect(Rect2(p + Vector2(-6, 1), Vector2(12, 4)), steel)
			for i in 3:
				var bx := -4.0 + i * 4.0
				ci.draw_colored_polygon(PackedVector2Array([p + Vector2(bx - 2, 1), p + Vector2(bx + 2, 1),
					p + Vector2(bx, -6)]), steel)
		3:
			ci.draw_colored_polygon(PackedVector2Array([p + Vector2(1, -7), p + Vector2(-5, 1), p + Vector2(-1, 1),
				p + Vector2(-2, 7), p + Vector2(5, -2), p + Vector2(1, -2)]), Color("7df9ff"))


static func gem(ci: CanvasItem, pos: Vector2, t := 0.0) -> void:
	var p := pos + Vector2(0, sin(t * 3.0) * 1.5)
	var a := Color("ff5d8f")
	ci.draw_colored_polygon(PackedVector2Array([p + Vector2(0, -6), p + Vector2(5, -1), p + Vector2(0, 6),
		p + Vector2(-5, -1)]), a)
	ci.draw_colored_polygon(PackedVector2Array([p + Vector2(0, -6), p + Vector2(5, -1), p + Vector2(0, 0)]),
		a.lightened(0.45))
	ci.draw_line(p + Vector2(-5, -1), p + Vector2(5, -1), a.darkened(0.3), 1.0)


static func _hash(x: int, y: int) -> int:
	return absi((x * 73856093) ^ (y * 19349663)) % 1000


## Draws one tile. `open_above` tells whether the cell above is free.
static func tile(ci: CanvasItem, c: int, tx: int, ty: int, th: Dictionary, open_above: bool, size := 20.0) -> void:
	var o := Vector2(tx, ty) * size
	var k := size / 20.0
	match c:
		Arenas.SOLID:
			ci.draw_rect(Rect2(o, Vector2(size, size)), th.tile)
			ci.draw_rect(Rect2(o + Vector2(0, size - 3 * k), Vector2(size, 3 * k)), th.dark)
			var h := _hash(tx, ty)
			ci.draw_rect(Rect2(o + Vector2(3 + h % 11, 7 + h % 7) * k, Vector2(3, 2) * k), th.dark)
			ci.draw_rect(Rect2(o + Vector2(2 + h % 5, 12 + h % 3) * k, Vector2(2, 2) * k), th.tile.lightened(0.12))
			if open_above:
				ci.draw_rect(Rect2(o, Vector2(size, 4 * k)), th.top)
				ci.draw_rect(Rect2(o + Vector2(2 + h % 9, 4) * k, Vector2(3, 2) * k), th.top)
				ci.draw_rect(Rect2(o + Vector2(12 + h % 4, 4) * k, Vector2(2, 3) * k), th.top)
		Arenas.ICE:
			ci.draw_rect(Rect2(o, Vector2(size, size)), Color("9fd8ff"))
			ci.draw_rect(Rect2(o, Vector2(size, 3 * k)), Color("f2fbff"))
			ci.draw_line(o + Vector2(4, 16) * k, o + Vector2(12, 6) * k, Color(1, 1, 1, 0.6), k)
			ci.draw_line(o + Vector2(11, 17) * k, o + Vector2(16, 11) * k, Color(1, 1, 1, 0.4), k)
			ci.draw_rect(Rect2(o + Vector2(0, size - 2 * k), Vector2(size, 2 * k)), Color("5fa6d8"))
		Arenas.ONEWAY:
			ci.draw_rect(Rect2(o, Vector2(size, 5 * k)), th.top.darkened(0.15))
			ci.draw_rect(Rect2(o, Vector2(size, 2 * k)), th.top)
			ci.draw_rect(Rect2(o + Vector2(9, 5) * k, Vector2(2, 3) * k), th.dark)
		Arenas.THORN:
			for i in 3:
				var bx := o.x + (1 + i * 6.5) * k
				ci.draw_colored_polygon(PackedVector2Array([Vector2(bx, o.y + size), Vector2(bx + 5.5 * k, o.y + size),
					Vector2(bx + 2.75 * k, o.y + 6 * k)]), Color("e8ecf5"))
				ci.draw_line(Vector2(bx + 2.75 * k, o.y + 6 * k), Vector2(bx + 5.5 * k, o.y + size), Color("8a93ad"), k)
		Arenas.BOUNCE:
			ci.draw_rect(Rect2(o + Vector2(0, 8) * k, Vector2(size, 12 * k)), th.dark)
			ci.draw_rect(Rect2(o + Vector2(3, 4) * k, Vector2(14, 5) * k), Color("8a93ad"))
			ci.draw_rect(Rect2(o + Vector2(1, 0) * k, Vector2(18, 5) * k), Color("ff5d8f"))
			ci.draw_rect(Rect2(o + Vector2(1, 0) * k, Vector2(18, 2) * k), Color("ffa3c0"))
		Arenas.CRATE, Arenas.USED:
			var live := c == Arenas.CRATE
			var wood := Color("c98a4b") if live else Color("6b5a4f")
			ci.draw_rect(Rect2(o, Vector2(size, size)), wood)
			ci.draw_rect(Rect2(o, Vector2(size, size)), wood.darkened(0.4), false, 2 * k)
			if live:
				ci.draw_rect(Rect2(o + Vector2(8, 1) * k, Vector2(4, 18) * k), Color("3df5d0"))
				ci.draw_rect(Rect2(o + Vector2(1, 8) * k, Vector2(18, 4) * k), Color("3df5d0"))
				ci.draw_rect(Rect2(o + Vector2(7, 7) * k, Vector2(6, 6) * k), Color("eafffb"))
			else:
				ci.draw_line(o + Vector2(3, 3) * k, o + Vector2(17, 17) * k, wood.darkened(0.4), k)
		Arenas.CRUMBLE:
			var clay: Color = th.tile.lerp(th.top, 0.35)
			ci.draw_rect(Rect2(o + Vector2(1, 1) * k, Vector2(18, 18) * k), clay)
			ci.draw_rect(Rect2(o + Vector2(1, 1) * k, Vector2(18, 18) * k), th.dark, false, k)
			ci.draw_polyline(PackedVector2Array([o + Vector2(4, 2) * k, o + Vector2(9, 8) * k, o + Vector2(6, 12) * k,
				o + Vector2(11, 18) * k]), th.dark, k)
			ci.draw_line(o + Vector2(9, 8) * k, o + Vector2(15, 6) * k, th.dark, k)


static func _box(bg: Color, border: Color, bw := 1) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = border
	s.set_border_width_all(bw)
	s.set_corner_radius_all(4)
	s.content_margin_left = 8
	s.content_margin_right = 8
	s.content_margin_top = 3
	s.content_margin_bottom = 3
	return s


static func theme() -> Theme:
	var t := Theme.new()
	t.default_font_size = 11
	var accent := Color("3df5d0")
	t.set_stylebox("normal", "Button", _box(Color("1d2547"), Color("3a4680")))
	t.set_stylebox("hover", "Button", _box(Color("2a3566"), Color("5a6ac0")))
	t.set_stylebox("pressed", "Button", _box(Color("16806f"), accent))
	t.set_stylebox("disabled", "Button", _box(Color("161b33"), Color("262d4f")))
	var f := _box(Color(0, 0, 0, 0), accent, 2)
	t.set_stylebox("focus", "Button", f)
	t.set_color("font_color", "Button", Color("e8ecf5"))
	t.set_color("font_hover_color", "Button", Color.WHITE)
	t.set_color("font_focus_color", "Button", Color.WHITE)
	t.set_color("font_disabled_color", "Button", Color("5a6385"))
	t.set_stylebox("normal", "LineEdit", _box(Color("0f1430"), Color("3a4680")))
	t.set_stylebox("focus", "LineEdit", f)
	t.set_color("font_color", "LineEdit", Color.WHITE)
	t.set_color("font_placeholder_color", "LineEdit", Color("6a739a"))
	t.set_color("font_color", "Label", Color("e8ecf5"))
	t.set_stylebox("panel", "PanelContainer", _box(Color(0.06, 0.08, 0.18, 0.88), Color("3a4680")))
	return t

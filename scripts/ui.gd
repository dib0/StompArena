extends Control
## All menu screens. A screen is rebuilt from scratch whenever something on
## it changes, which keeps every screen a plain list of widgets.

var main: Node
var screen := "menu"
var status := ""
var _t := 0.0
var _focus := ""
var _drift: Array = []


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	theme = Art.theme()
	for i in 7:
		_drift.append({"x": randf() * 640.0, "y": randf() * 360.0, "vx": randf_range(-25, 25),
			"vy": randf_range(-18, 18), "c": i % 4})
	show_screen("menu")


func show_screen(s: String) -> void:
	screen = s
	_focus = ""
	_build.call_deferred()   # deferred: the button that asked for this is still busy
	Sfx.music("menu")


func refresh() -> void:
	var f := get_viewport().gui_get_focus_owner()
	_focus = str(f.name) if f != null else ""
	_build.call_deferred()


func _process(dt: float) -> void:
	if not visible:
		return
	_t += dt
	for d: Dictionary in _drift:
		d.x = fposmod(d.x + d.vx * dt, 640.0)
		d.y = fposmod(d.y + d.vy * dt, 360.0)
	queue_redraw()


func _draw() -> void:
	Art.gradient(self, Rect2(0, 0, 640, 360), Color("141a33"), Color("2b2f6b"))
	for d: Dictionary in _drift:
		Art.puff(self, Vector2(d.x, d.y), Cfg.COLORS[d.c], 1 if d.vx > 0 else -1, _t * 8.0, 0.0, true,
			false, false, 0.22, 2.0)


# ---------------------------------------------------------------- widgets

func _build() -> void:
	for c in get_children():
		c.free()
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 5)
	center.add_child(box)
	call("_screen_" + screen, box)
	var f: Node = find_child(_focus, true, false) if _focus != "" else null
	if f == null:
		for b in find_children("*", "Button", true, false):
			if not b.disabled:
				f = b
				break
	if f is Control:
		f.grab_focus()


func _label(box: Container, txt: String, size := 11, col := Color("e8ecf5")) -> Label:
	var l := Label.new()
	l.text = txt
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", col)
	box.add_child(l)
	return l


func _button(box: Container, id: String, txt: String, cb: Callable, minw := 190.0) -> Button:
	var b := Button.new()
	b.name = id
	b.text = txt
	b.custom_minimum_size = Vector2(minw, 22)
	b.pressed.connect(func() -> void:
		Sfx.play("blip")
		cb.call())
	box.add_child(b)
	return b


## A "title  < value >" row.
func _selector(box: Container, id: String, title: String, value: String, change: Callable, on := true) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 4)
	box.add_child(row)
	var l := Label.new()
	l.text = title
	l.custom_minimum_size = Vector2(52, 0)
	row.add_child(l)
	if on:
		_button(row, id + "L", "<", func() -> void:
			change.call(-1)
			refresh(), 22.0)
	var v := Label.new()
	v.text = value
	v.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.custom_minimum_size = Vector2(150, 0)
	row.add_child(v)
	if on:
		_button(row, id + "R", ">", func() -> void:
			change.call(1)
			refresh(), 22.0)


func _match_settings(box: Container, id: String, on := true) -> void:
	_selector(box, id + "a", "Arena", Arenas.LIST[Cfg.arena].name, func(d: int) -> void:
		Cfg.arena = posmod(Cfg.arena + d, Arenas.LIST.size()), on)
	_selector(box, id + "m", "Mode", Cfg.MODES[Cfg.mode].name, func(d: int) -> void:
		Cfg.mode = posmod(Cfg.mode + d, Cfg.MODES.size()), on)
	var m: Dictionary = Cfg.MODES[Cfg.mode]
	_selector(box, id + "g", "Goal", "%d %s" % [m.goals[Cfg.goal], m.unit], func(d: int) -> void:
		Cfg.goal = posmod(Cfg.goal + d, 3), on)
	_label(box, m.help, 9, Color("9aa6d6"))


func _preview(box: Container) -> void:
	var p := Control.new()
	p.custom_minimum_size = Vector2(224, 126)
	box.add_child(p)
	var arena: Dictionary = Arenas.LIST[Cfg.arena]
	var th: Dictionary = Arenas.THEMES[arena.theme]
	var tiles := Arenas.tiles(Cfg.arena)
	p.draw.connect(func() -> void:
		Art.gradient(p, Rect2(0, 0, 224, 126), th.sky_a, th.sky_b)
		for ty in Cfg.ROWS:
			for tx in Cfg.COLS:
				var c := tiles[ty * Cfg.COLS + tx]
				if c != Arenas.EMPTY:
					Art.tile(p, c, tx, ty, th, ty > 0 and tiles[(ty - 1) * Cfg.COLS + tx] == Arenas.EMPTY, 7.0)
		p.draw_rect(Rect2(0, 0, 224, 126), Color("3a4680"), false, 1.0))


# ---------------------------------------------------------------- screens

func _screen_menu(box: VBoxContainer) -> void:
	_label(box, "STOMPYARD", 40, Color("3df5d0"))
	_label(box, "a stomp arena for one to four puffs", 11, Color("9aa6d6"))
	box.add_child(_gap(8))
	_button(box, "local", "Local match", func() -> void: show_screen("setup"))
	_menu_online(box)
	_button(box, "how", "How to play", func() -> void: show_screen("how"))
	_button(box, "sfx", "Sound: %s" % ("on" if Cfg.sfx_on else "off"), func() -> void:
		Cfg.sfx_on = not Cfg.sfx_on
		Cfg.save()
		refresh())
	_button(box, "music", "Music: %s" % ("on" if Cfg.music_on else "off"), func() -> void:
		Cfg.music_on = not Cfg.music_on
		Cfg.save()
		Sfx.refresh()
		refresh())
	if not OS.has_feature("web"):
		_button(box, "quit", "Quit", func() -> void: get_tree().quit())
	if status != "":
		_label(box, status, 10, Color("ffd166"))


func _menu_online(_box: VBoxContainer) -> void:
	pass


func _gap(h: float) -> Control:
	var c := Control.new()
	c.custom_minimum_size = Vector2(0, h)
	return c


func _slot_text(sl: Dictionary) -> String:
	match int(sl.kind):
		Cfg.HUMAN:
			return Cfg.DEVICES[sl.dev]
		Cfg.BOT:
			return "Computer"
	return "Off"


func _cycle_slot(sl: Dictionary) -> void:
	# Off -> each input device -> Computer -> Off
	if sl.kind == Cfg.OFF:
		sl.kind = Cfg.HUMAN
		sl.dev = 0
	elif sl.kind == Cfg.HUMAN:
		if sl.dev + 1 < Cfg.DEVICES.size():
			sl.dev += 1
		else:
			sl.kind = Cfg.BOT
	else:
		sl.kind = Cfg.OFF


func _screen_setup(box: VBoxContainer) -> void:
	_label(box, "Local match", 18, Color("3df5d0"))
	var cols := HBoxContainer.new()
	cols.add_theme_constant_override("separation", 16)
	box.add_child(cols)
	var lft := VBoxContainer.new()
	lft.add_theme_constant_override("separation", 4)
	cols.add_child(lft)
	var rgt := VBoxContainer.new()
	rgt.add_theme_constant_override("separation", 4)
	cols.add_child(rgt)

	var count := 0
	var humans := 0
	var used := {}
	var clash := false
	for i in 4:
		var sl: Dictionary = Cfg.slots[i]
		var row := HBoxContainer.new()
		lft.add_child(row)
		var l := Label.new()
		l.text = Cfg.COLOR_NAMES[i]
		l.custom_minimum_size = Vector2(52, 0)
		l.add_theme_color_override("font_color", Cfg.COLORS[i])
		row.add_child(l)
		_button(row, "slot%d" % i, _slot_text(sl), func() -> void:
			_cycle_slot(sl)
			refresh(), 130.0)
		if sl.kind != Cfg.OFF:
			count += 1
		if sl.kind == Cfg.HUMAN:
			humans += 1
			if used.has(sl.dev):
				clash = true
			used[sl.dev] = true
	lft.add_child(_gap(4))
	_match_settings(lft, "s")

	_preview(rgt)
	for i in 4:
		var sl: Dictionary = Cfg.slots[i]
		if sl.kind == Cfg.HUMAN:
			_label(rgt, "%s: %s" % [Cfg.COLOR_NAMES[i], Cfg.DEVICE_HELP[sl.dev]], 9, Cfg.COLORS[i])

	var warn := ""
	if count < 2:
		warn = "Turn on at least two puffs."
	elif clash:
		warn = "Two puffs share the same controls."
	if warn != "":
		_label(box, warn, 10, Color("ffd166"))
	var row2 := HBoxContainer.new()
	row2.alignment = BoxContainer.ALIGNMENT_CENTER
	row2.add_theme_constant_override("separation", 8)
	box.add_child(row2)
	_button(row2, "back", "Back", func() -> void: show_screen("menu"), 110.0)
	var go := _button(row2, "go", "Start", func() -> void:
		Cfg.save()
		main.start_match(Cfg.match_config(Cfg.slots)), 150.0)
	go.disabled = warn != ""
	if _focus == "":
		_focus = "go"


func _screen_how(box: VBoxContainer) -> void:
	_label(box, "How to play", 18, Color("3df5d0"))
	_label(box, "Land on another puff's head to stomp it. Do not get stomped yourself.\n" +
		"The arena wraps around: walk off one side and you come back on the other.\n" +
		"Hit a ribbon crate from below for a power-up. Hitting a block from below\n" +
		"also knocks out whoever stands on it. Hold jump while stomping to bounce higher.\n" +
		"Down + jump drops through thin platforms. Thorns are bad for you.", 10)
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 10)
	box.add_child(grid)
	var rows := [
		[0, "Seeds: five shots to throw at others"],
		[1, "Feather: one extra jump in the air"],
		[2, "Thorn cap: the next puff that stomps you is out instead"],
		[3, "Zoom: run faster for ten seconds"],
	]
	for r in rows:
		var ic := Control.new()
		ic.custom_minimum_size = Vector2(20, 18)
		var k: int = r[0]
		ic.draw.connect(func() -> void: Art.power(ic, Vector2(10, 9), k))
		grid.add_child(ic)
		var l := Label.new()
		l.text = r[1]
		l.add_theme_font_size_override("font_size", 10)
		grid.add_child(l)
	_label(box, "Keyboard: WASD + F  /  Arrows + slash  /  IJKL + O.   Gamepad: stick, A, X.\n" +
		"Esc pauses. Touch screens get on-screen buttons.", 10, Color("9aa6d6"))
	_button(box, "back", "Back", func() -> void: show_screen("menu"))

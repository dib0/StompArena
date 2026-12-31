extends Control
## All menu screens. A screen is rebuilt from scratch whenever something on
## it changes, which keeps every screen a plain list of widgets.

var main: Node
var screen := "menu"
var status := ""
var _t := 0.0
var _focus := ""
var _drift: Array = []

# online
var join_code := ""
var room_slots: Array = []
var _copied := ""


var _quiet := 0.0        # no focus tick right after a screen is built
var _content: Control
var _decor: Control
var _lights: Control


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	theme = Art.theme()
	for i in 8:
		_drift.append({"x": randf() * 640.0, "y": randf() * 360.0, "vx": randf_range(-25, 25) + (12.0 if i % 2 else -12.0),
			"vy": randf_range(-14, 14), "c": i % 4, "s": randf_range(1.2, 2.6), "p": randf() * 6.0})
	add_child(Fx.sky(Arenas.THEMES["neon"]))
	_decor = Control.new()
	_decor.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_decor.draw.connect(_draw_decor)
	add_child(_decor)
	_lights = Control.new()
	_lights.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_lights.material = Fx.add_mat()
	_lights.draw.connect(_draw_lights)
	add_child(_lights)
	_content = Control.new()
	_content.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_content.mouse_filter = Control.MOUSE_FILTER_PASS
	add_child(_content)
	show_screen("menu")
	Net.room_entered.connect(_on_room_entered)
	Net.peers_changed.connect(_on_peers_changed)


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
	_quiet = maxf(0.0, _quiet - dt)
	if not visible:
		return
	_t += dt
	for d: Dictionary in _drift:
		d.x = fposmod(d.x + d.vx * dt + 40.0, 720.0) - 40.0
		d.y = fposmod(d.y + (d.vy + sin(_t * 0.8 + d.p) * 10.0) * dt + 40.0, 440.0) - 40.0
	_decor.queue_redraw()
	_lights.queue_redraw()


func _draw_decor() -> void:
	for d: Dictionary in _drift:
		Art.puff(_decor, Vector2(d.x, d.y), Cfg.COLORS[d.c], 1 if d.vx > 0 else -1, _t * 7.0 + d.p,
			sin(_t * 0.8 + d.p) * 200.0, false, false, false, 0.55, d.s, 0.0, fmod(_t + d.p, 3.5) < 0.12,
			Vector2.ZERO, d.c, 1 if fmod(_t * 0.3 + d.p, 4.0) < 1.0 else 0)
	_decor.draw_rect(Rect2(0, 0, 640, 360), Color(0.02, 0.02, 0.1, 0.38))
	if screen == "menu":
		_draw_title()


## The name of the game, letter by letter: each one bobs on a wave and the
## colours run through it. A puff hops along the top.
func _draw_title() -> void:
	var txt := "STOMP ARENA"
	var f := Art.font()
	var size := 50
	var total := f.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
	var x := 320.0 - total * 0.5
	var hop_i := int(_t * 2.5) % txt.length()
	for i in txt.length():
		var ch := txt[i]
		var w := f.get_string_size(ch, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
		var y := 92.0 - absf(sin(_t * 2.2 - i * 0.45)) * 5.0
		var landed := 1.0 - clampf(fmod(_t * 2.5, 1.0) * 3.0, 0.0, 1.0) if i == hop_i else 0.0
		y += landed * 3.0
		var col := Color("2ff3e0").lerp(Color("ff4fd8"), 0.5 + 0.5 * sin(_t * 1.3 + i * 0.5))
		_decor.draw_string_outline(f, Vector2(x, y + 3.0), ch, HORIZONTAL_ALIGNMENT_LEFT, -1, size, 10, Color(0.03, 0.03, 0.15, 0.9))
		_decor.draw_string_outline(f, Vector2(x, y), ch, HORIZONTAL_ALIGNMENT_LEFT, -1, size, 6, col.darkened(0.45))
		_decor.draw_string(f, Vector2(x, y), ch, HORIZONTAL_ALIGNMENT_LEFT, -1, size, col.lerp(Color.WHITE, 0.72))
		if i == hop_i and ch != " ":
			var up := sin(fmod(_t * 2.5, 1.0) * PI)
			Art.puff(_decor, Vector2(x + w * 0.5, y - 36.0 - up * 16.0), Cfg.COLORS[1], 1, 0.0, cos(fmod(_t * 2.5, 1.0) * PI) * -300.0,
				false, false, false, 1.0, 1.3, 0.0, false, Vector2.ZERO, 1, 1)
		x += w


func _draw_lights() -> void:
	for d: Dictionary in _drift:
		Fx.light(_lights, Vector2(d.x, d.y - 8.0 * d.s), 30.0 * d.s, Color(Cfg.COLORS[d.c], 0.16))
	if screen == "menu":
		Fx.light(_lights, Vector2(320, 78), 210.0, Color(0.18, 0.95, 0.88, 0.16 + 0.04 * sin(_t * 2.0)))
		Fx.light(_lights, Vector2(320, 78), 110.0, Color(1.0, 0.31, 0.85, 0.1))


# ---------------------------------------------------------------- widgets

func _build() -> void:
	_quiet = 0.2
	for c in _content.get_children():
		c.free()
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_content.add_child(center)
	if _focus == "":     # a new screen fades and slides in; a refresh does not
		center.modulate.a = 0.0
		center.position.y = 10.0
		var tw := center.create_tween().set_parallel(true)
		tw.tween_property(center, "modulate:a", 1.0, 0.22)
		tw.tween_property(center, "position:y", 0.0, 0.25).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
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
	b.focus_entered.connect(func() -> void:
		if _quiet <= 0.0:
			Sfx.play("tick", 1.0, -8.0))
	b.pressed.connect(func() -> void:
		Sfx.play("back" if id in ["back", "leave", "cancel", "quit"] else "ok", 1.0, -6.0)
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
	_selector(box, id + "d", "Bots", Cfg.DIFFICULTIES[Cfg.difficulty], func(d: int) -> void:
		Cfg.difficulty = posmod(Cfg.difficulty + d, 3), on)
	_label(box, m.help, 9, Color("9aa6d6"))
	_label(box, Cfg.DIFFICULTY_HELP[Cfg.difficulty], 9, Color("9aa6d6"))


func _preview(box: Container) -> void:
	var p := Control.new()
	p.custom_minimum_size = Vector2(224, 126)
	box.add_child(p)
	var arena: Dictionary = Arenas.LIST[Cfg.arena]
	var th: Dictionary = Arenas.THEMES[arena.theme]
	var tiles := Arenas.tiles(Cfg.arena)
	var sky := Fx.sky(th)
	sky.size = Vector2(224, 126)
	p.add_child(sky)
	var front := Control.new()
	front.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.add_child(front)
	front.draw.connect(func() -> void:
		Art.grid(front, tiles, th, 7.0)
		front.draw_rect(Rect2(0, 0, 224, 126), Color("4a58a8"), false, 1.5))


# ---------------------------------------------------------------- screens

func _screen_menu(box: VBoxContainer) -> void:
	box.add_child(_gap(58))        # the title is drawn by _draw_title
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


func _menu_online(box: VBoxContainer) -> void:
	_button(box, "online", "Online match", func() -> void:
		status = ""
		show_screen("online"))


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
	_label(box, "Local match", 18, Color("2ff3e0"))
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
			var help: String = Cfg.DEVICE_HELP[sl.dev]
			if OS.has_feature("mobile"):      # a phone: the first player gets the buttons on the screen
				help = "buttons on the screen, or a gamepad"
			_label(rgt, "%s: %s" % [Cfg.COLOR_NAMES[i], help], 9, Cfg.COLORS[i])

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
	_label(box, "How to play", 18, Color("2ff3e0"))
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
		[0, "Seeds: five shots to throw. The throw key only works while you have these"],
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
	_label(box, "Keyboard: WASD + F  /  Arrows + slash or Shift  /  IJKL + O.   Gamepad: stick, A, X.\n" +
		"Esc pauses. Touch screens get on-screen buttons.", 10, Color("9aa6d6"))
	_button(box, "back", "Back", func() -> void: show_screen("menu"))


# ---------------------------------------------------------------- online

func _edit(box: Container, id: String, value: String, hint: String, changed: Callable, maxlen := 12) -> LineEdit:
	var e := LineEdit.new()
	e.name = id
	e.text = value
	e.placeholder_text = hint
	e.max_length = maxlen
	e.custom_minimum_size = Vector2(190, 22)
	e.text_changed.connect(changed)
	box.add_child(e)
	return e


func _screen_online(box: VBoxContainer) -> void:
	_label(box, "Online match", 18, Color("2ff3e0"))
	if Net.connecting:
		_label(box, "Connecting to the room server...", 11)
		_button(box, "cancel", "Cancel", func() -> void:
			Net.leave()
			refresh())
		return
	_label(box, "Your name", 9, Color("9aa6d6"))
	_edit(box, "name", Cfg.player_name, "Puff", func(t: String) -> void: Cfg.player_name = t)
	box.add_child(_gap(4))
	_button(box, "create", "Create a room", func() -> void:
		_go_online("")
	)
	box.add_child(_gap(4))
	_label(box, "Or join with a room code", 9, Color("9aa6d6"))
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_child(row)
	var code := _edit(row, "code", join_code, "ABCDE", func(t: String) -> void: join_code = t, 8)
	code.custom_minimum_size = Vector2(110, 22)
	code.text_submitted.connect(func(_t: String) -> void: _go_online(join_code))
	_button(row, "join", "Join", func() -> void: _go_online(join_code), 76.0)
	box.add_child(_gap(4))
	_label(box, "Room server (leave empty for %s)" % Net.default_url(), 9, Color("9aa6d6"))
	_edit(box, "server", Cfg.server_url, Net.default_url(), func(t: String) -> void: Cfg.server_url = t, 200)
	if status != "":
		_label(box, status, 10, Color("ffd166"))
	_button(box, "back", "Back", func() -> void:
		status = ""
		show_screen("menu"))
	if _focus == "":
		_focus = "join" if join_code != "" else "create"


func _go_online(code: String) -> void:
	Cfg.player_name = Cfg.clean_name(Cfg.player_name)
	Cfg.server_url = Cfg.server_url.strip_edges()
	Cfg.save()
	status = ""
	if code.strip_edges() == "":
		Net.create(Cfg.player_name)
	else:
		Net.join(code, Cfg.player_name)
	refresh()


func _on_room_entered() -> void:
	status = ""
	_copied = ""
	room_slots = []
	for i in 4:
		room_slots.append({"kind": Cfg.OFF, "dev": -1, "name": Cfg.COLOR_NAMES[i], "peer": 0})
	show_screen("lobby")


## Host: keeps the seats in step with who is in the room.
func _on_peers_changed() -> void:
	if Net.room == "":
		return
	if Net.is_host():
		for sl: Dictionary in room_slots:
			if sl.kind == Cfg.HUMAN and not Net.peers.has(sl.peer):
				sl.kind = Cfg.OFF
				sl.peer = 0
		for id in Net.peers:
			var seated := false
			for sl: Dictionary in room_slots:
				if sl.kind == Cfg.HUMAN and sl.peer == id:
					sl.name = Net.peers[id]
					seated = true
			if seated:
				continue
			for want in [Cfg.OFF, Cfg.BOT]:
				for sl: Dictionary in room_slots:
					if not seated and sl.kind == want:
						sl.kind = Cfg.HUMAN
						sl.peer = id
						sl.name = Net.peers[id]
						seated = true
		send_lobby()
	if screen == "lobby" and visible:
		refresh()


func send_lobby() -> void:
	if Net.is_host():
		Net.send_all({"k": "lobby", "slots": room_slots, "arena": Cfg.arena, "mode": Cfg.mode, "goal": Cfg.goal,
			"skill": Cfg.difficulty})


## Guest: the host told us what the room looks like.
func on_lobby(d: Dictionary) -> void:
	var s = d.get("slots")
	if not (s is Array) or s.size() != 4:
		return
	var out := []
	for sl in s:
		if not (sl is Dictionary):
			return
		out.append({"kind": clampi(int(sl.get("kind", 0)), Cfg.OFF, Cfg.BOT), "dev": -1,
			"peer": int(sl.get("peer", 0)), "name": Cfg.clean_name(str(sl.get("name", "")))})
	room_slots = out
	Cfg.arena = clampi(int(d.get("arena", 0)), 0, Arenas.LIST.size() - 1)
	Cfg.mode = clampi(int(d.get("mode", 0)), 0, Cfg.MODES.size() - 1)
	Cfg.goal = clampi(int(d.get("goal", 1)), 0, 2)
	Cfg.difficulty = clampi(int(d.get("skill", 1)), 0, 2)
	if screen != "lobby":
		show_screen("lobby")
	else:
		refresh()


func invite_text() -> String:
	if OS.has_feature("web"):
		var base = JavaScriptBridge.eval("location.origin + location.pathname", true)
		if base != null:
			var link := "%s?room=%s" % [str(base), Net.room]
			if Cfg.server_url.strip_edges() != "":
				link += "&server=" + Cfg.server_url.strip_edges().uri_encode()
			return link
	return Net.room


func _screen_lobby(box: VBoxContainer) -> void:
	var host := Net.is_host()
	if host:
		send_lobby()
	_label(box, "Room %s" % Net.room, 20, Color("2ff3e0"))
	var web := OS.has_feature("web")
	_label(box, "Send this link to the others:" if web else "Others join with this room code.", 9, Color("9aa6d6"))
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_child(row)
	var link := LineEdit.new()
	link.text = invite_text()
	link.editable = false
	link.custom_minimum_size = Vector2(300 if web else 90, 22)
	row.add_child(link)
	_button(row, "copy", "Copied!" if _copied != "" else "Copy", func() -> void:
		DisplayServer.clipboard_set(invite_text())
		_copied = "y"
		refresh(), 70.0)

	var count := 0
	for i in room_slots.size():
		var sl: Dictionary = room_slots[i]
		var r := HBoxContainer.new()
		r.alignment = BoxContainer.ALIGNMENT_CENTER
		box.add_child(r)
		var l := Label.new()
		l.text = Cfg.COLOR_NAMES[i]
		l.custom_minimum_size = Vector2(52, 0)
		l.add_theme_color_override("font_color", Cfg.COLORS[i])
		r.add_child(l)
		if sl.kind != Cfg.OFF:
			count += 1
		if sl.kind == Cfg.HUMAN:
			var who: String = sl.name
			if sl.peer == Net.host_id:
				who += " (host)"
			if sl.peer == Net.my_id:
				who += " (you)"
			var n := Label.new()
			n.text = who
			n.custom_minimum_size = Vector2(170, 22)
			n.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			r.add_child(n)
		elif host:
			_button(r, "seat%d" % i, "Computer" if sl.kind == Cfg.BOT else "Open seat", func() -> void:
				sl.kind = Cfg.OFF if sl.kind == Cfg.BOT else Cfg.BOT
				sl.name = Cfg.COLOR_NAMES[i]
				refresh(), 170.0)
		else:
			var n2 := Label.new()
			n2.text = "Computer" if sl.kind == Cfg.BOT else "Open seat"
			n2.custom_minimum_size = Vector2(170, 22)
			n2.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			n2.add_theme_color_override("font_color", Color("6a739a"))
			r.add_child(n2)
	if room_slots.is_empty():
		_label(box, "Waiting for the host...", 10)

	var settings := VBoxContainer.new()
	settings.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	box.add_child(settings)
	_match_settings(settings, "l", host)
	var row2 := HBoxContainer.new()
	row2.alignment = BoxContainer.ALIGNMENT_CENTER
	row2.add_theme_constant_override("separation", 8)
	box.add_child(row2)
	_button(row2, "leave", "Leave room", func() -> void:
		Net.leave()
		show_screen("menu"), 110.0)
	if host:
		var go := _button(row2, "go", "Start", start_online, 150.0)
		go.disabled = count < 2
		if count < 2:
			_label(box, "Wait for someone to join, or seat a computer player.", 9, Color("ffd166"))
		elif _focus == "":
			_focus = "go"
	else:
		_label(box, "The host starts the match.", 9, Color("9aa6d6"))


func start_online() -> void:
	if not Net.is_host():
		return
	Cfg.save()
	var cfg := Cfg.match_config(room_slots)
	Net.lock(true)
	Net.send_all({"k": "start", "cfg": cfg})
	main.start_match(cfg, true)

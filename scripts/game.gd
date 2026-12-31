extends Node2D
## One match. Rule outcomes are "events" (small arrays): the side that owns
## the rules decides them and everybody applies them the same way.

signal finished   # match is over and the player wants to go on
signal left       # player quit the match

const Bot := preload("res://scripts/bot.gd")
const Nav := preload("res://scripts/nav.gd")

const W := 640.0
const H := 360.0
const T := 20.0

enum { BY_STOMP, BY_HAZARD, BY_SEED, BY_BUMP, BY_CAP }
enum { SEEDS, FEATHER, CAP, ZOOM }
const POWER_NAMES := ["Seeds", "Feather", "Thorn cap", "Zoom"]

var cfg := {}
var online := false
var auth := true          # this side decides the rules (always true offline, the host online)
var mode := 0
var goal := 5
var skill := 1            # how clever the computer players are, 0 to 2
var nav                   # routes for computer players (rule keeper only)
var th := {}

var tiles := PackedByteArray()
var spawns: Array = []
var players: Array = [null, null, null, null]
var items := {}
var gems := {}
var projs := {}
var parts: Array = []
var scores := [0, 0, 0, 0]
var lives := [0, 0, 0, 0]
var time_left := 0.0
var over := false
var winner := -2
var over_t := 0.0
var paused := false
var clock := 0.0
var tick_n := 0
var kills := 0            # counts every knock-out, bots use it to notice a stalemate

# rule keeper only
var _next_id := 1
var _timers: Array = []
var _gem_t := 1.0
var _sec := 0.0

var _world: Node2D
var _tl: Node2D
var _fx: Node2D
var _lit: Node2D
var _hud: Node2D
var _post: ColorRect
var _overlay: Control
var _touches := {}
var _touch_seen := false
var _banner := ""
var _banner_t := 0.0

# looks only
var _amb: Array = []
var _shake := 0.0
var _punch := 0.0
var _freeze := 0
var _pop := [0.0, 0.0, 0.0, 0.0]
var _streak := [0, 0, 0, 0]
var _trail := [[], [], [], []]
var _tufts: Array = []
var _call := ""          # a call-out across the screen, like DOUBLE STOMP
var _call_t := 0.0
var _call_col := Color.WHITE
var _wave := -1.0
var _close := false       # the match is about to be decided
var _heat := 0.0
var _rolled := false
var _bg: Node2D
var _pod: Node2D
var _wave_at := Vector2(0.5, 0.5)
var _panel_box: StyleBoxFlat


func _ready() -> void:
	mode = cfg.mode
	goal = cfg.goal
	skill = int(cfg.get("skill", 1))
	var arena: Dictionary = Arenas.LIST[cfg.arena]
	th = Arenas.THEMES[arena.theme]
	tiles = Arenas.tiles(cfg.arena)
	spawns = Arenas.spawns(cfg.arena)
	time_left = float(goal) if mode == 3 else 0.0
	var n := 0
	for i in 4:
		var sl: Dictionary = cfg.slots[i]
		if sl.kind == Cfg.OFF:
			continue
		var p := Puff.new()
		p.slot = i
		p.label = sl.name
		p.kind = sl.kind
		p.dev = sl.dev
		p.peer = sl.peer
		p.bot = sl.kind == Cfg.BOT
		p.color = Cfg.COLORS[i]
		p.local = _is_local(p)
		p.respawn_t = 2.25 + n * 0.12     # after the countdown
		players[i] = p
		lives[i] = goal if mode == 0 else 0
		n += 1

	for i in 46:
		_amb.append({"x": randf() * W, "y": randf() * H, "s": randf() * 100.0, "z": randf_range(0.4, 1.0)})
	_panel_box = Art.glass()
	_touch_seen = OS.has_feature("mobile")      # phones show the buttons from the start
	if th.tuft:
		for ty in range(1, Cfg.ROWS):
			for tx in Cfg.COLS:
				if tile(tx, ty) == Arenas.SOLID and not is_solid(tile(tx, ty - 1)) and tile(tx, ty - 1) != Arenas.THORN:
					for k in 2:
						var h := absi((tx * 73856093) ^ (ty * 19349663) ^ (k * 83492791)) % 1000
						if h % 3 != 0:
							_tufts.append(Vector3(tx * T + 2.0 + h % 17, ty * T, 4.0 + h % 4))

	add_child(Fx.sky(th))
	_bg = Node2D.new()
	_bg.draw.connect(_draw_bg.bind(_bg))
	add_child(_bg)
	_world = Node2D.new()
	add_child(_world)
	_tl = _layer(_draw_tiles)
	_fx = _layer(_draw_fx)
	_lit = _layer(_draw_lights)
	_lit.material = Fx.add_mat()
	var hl := CanvasLayer.new()
	hl.layer = 2
	add_child(hl)
	_hud = Node2D.new()
	_hud.draw.connect(_draw_hud.bind(_hud))
	hl.add_child(_hud)
	_pod = Node2D.new()
	_pod.draw.connect(_draw_podium.bind(_pod))
	hl.add_child(_pod)
	var pl := CanvasLayer.new()
	pl.layer = 5
	add_child(pl)
	_post = Fx.post()
	pl.add_child(_post)
	var cl := CanvasLayer.new()
	cl.layer = 10
	add_child(cl)
	_overlay = Control.new()
	_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_overlay.theme = Art.theme()
	_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay.process_mode = Node.PROCESS_MODE_ALWAYS
	cl.add_child(_overlay)
	_banner = "%s  -  %s" % [arena.name, Cfg.MODES[mode].name]
	_banner_t = 2.5
	Sfx.music(arena.theme)
	if auth:
		nav = Nav.new()
		nav.setup(self)


## Whether this side moves the player: your own puff, and the bots on the host.
func _is_local(p: Puff) -> bool:
	if not online:
		return true
	if p.kind == Cfg.BOT:
		return auth
	return p.peer == Net.my_id


func _exit_tree() -> void:
	Engine.time_scale = 1.0
	Sfx.muffle(false)
	Sfx.tension(false)


func _layer(cb: Callable) -> Node2D:
	var n := Node2D.new()
	_world.add_child(n)
	n.draw.connect(cb.bind(n))
	return n


# ---------------------------------------------------------------- helpers

func tile(tx: int, ty: int) -> int:
	return tiles[posmod(ty, Cfg.ROWS) * Cfg.COLS + posmod(tx, Cfg.COLS)]


func is_solid(c: int) -> bool:
	return c == Arenas.SOLID or c == Arenas.ICE or c == Arenas.CRATE or c == Arenas.USED \
		or c == Arenas.CRUMBLE or c == Arenas.BOUNCE


func solid(tx: int, ty: int) -> bool:
	return is_solid(tile(tx, ty))


func _set_tile(tx: int, ty: int, c: int) -> void:
	tiles[posmod(ty, Cfg.ROWS) * Cfg.COLS + posmod(tx, Cfg.COLS)] = c
	_tl.queue_redraw()


## Shortest horizontal / vertical distance on the wrapping field.
func wd(d: float) -> float:
	return fposmod(d + W * 0.5, W) - W * 0.5


func hd(d: float) -> float:
	return fposmod(d + H * 0.5, H) - H * 0.5


# Particles. k: 0 spark (glows), 1 dust, 2 ring, 3 confetti, 4 text, 5 light beam.
func _part(k: int, x: float, y: float, vx: float, vy: float, grav: float, life: float, col: Color, extra = null) -> void:
	if parts.size() < 500:
		parts.append({"k": k, "x": x, "y": y, "vx": vx, "vy": vy, "g": grav, "t": life, "t0": life, "c": col, "e": extra})


func burst(x: float, y: float, col: Color, n: int) -> void:
	for i in n:
		var a := randf() * TAU
		var sp := randf_range(40.0, 170.0)
		_part(0, x, y - 5.0, cos(a) * sp, sin(a) * sp - 50.0, 420.0, randf_range(0.3, 0.7), col.lightened(randf() * 0.4))


func dust(x: float, y: float, n: int) -> void:
	for i in n:
		_part(1, x + randf_range(-5, 5), y - 1.0, randf_range(-45, 45), randf_range(-22, -4), -10.0,
			randf_range(0.25, 0.5), Color(1, 1, 1, 0.5), randf_range(2.0, 4.5))


func ring(x: float, y: float, col: Color, size := 34.0) -> void:
	_part(2, x, y, 0.0, 0.0, 0.0, 0.35, col, size)


func popup(x: float, y: float, txt: String, col: Color) -> void:
	_part(4, x, y, 0.0, -34.0, 0.0, 0.9, col, txt)


## Tells a player why the throw button did nothing.
func no_seeds(p: Puff) -> void:
	popup(p.x, p.y - 26.0, "no seeds - hit a crate", Color("ffd166"))
	Sfx.play("bump", 0.6, -10.0, p.x)


func shake(amount: float) -> void:
	_shake = maxf(_shake, amount)


func active() -> Array:
	var out := []
	for p in players:
		if p != null:
			out.append(p)
	return out


# ---------------------------------------------------------------- loop

func _physics_process(dt: float) -> void:
	if paused:
		return
	if _freeze > 0:       # a few still frames sell an impact
		_freeze -= 1
		return
	sim(dt)


func _process(dt: float) -> void:
	clock += dt
	_banner_t -= dt
	_shake = maxf(0.0, _shake - dt * 22.0)
	_punch = maxf(0.0, _punch - dt * 5.0)
	for i in 4:
		_pop[i] = maxf(0.0, _pop[i] - dt * 3.0)
	_call_t = maxf(0.0, _call_t - dt)
	if _wave >= 0.0:
		_wave += dt * 2.4
		if _wave > 1.0:
			_wave = -1.0
	_heat = move_toward(_heat, 1.0 if _close and not over else 0.0, dt * 1.5)
	_post.material.set_shader_parameter("heat", _heat)
	_post.material.set_shader_parameter("punch", _punch)
	_post.material.set_shader_parameter("wave", _wave)
	_post.material.set_shader_parameter("wave_at", _wave_at)
	_post.material.set_shader_parameter("orb", th.orb)
	_post.material.set_shader_parameter("ray_color", Vector3(th.glow.r, th.glow.g, th.glow.b))
	_post.material.set_shader_parameter("bright", clampf(1.25 - th.sky_b.get_luminance() * 1.6, 0.25, 1.0))
	# the view pulls back as the match opens, and after the last knock-out
	# it leans in on the winner
	var z := 1.0 + 0.22 * (1.0 - smoothstep(0.0, 2.0, tick_n / 60.0))
	var focus := Vector2(W, H) * 0.5
	if over:
		z = 1.0 + 0.16 * smoothstep(0.0, 1.2, over_t)
		if winner >= 0 and players[winner] != null and players[winner].alive:
			focus = Vector2(players[winner].x, players[winner].y - 10.0)
	_world.scale = Vector2(z, z)
	_world.position = -focus * (z - 1.0) + Vector2(randf_range(-1, 1), randf_range(-1, 1)) * _shake
	_fx.queue_redraw()
	_lit.queue_redraw()
	_hud.queue_redraw()
	_bg.queue_redraw()
	_pod.queue_redraw()


## One simulation step. Also called directly by the self-test.
func sim(dt: float) -> void:
	tick_n += 1
	if over:
		over_t += dt
		if over_t > 0.5 and not _rolled:
			_rolled = true
			Sfx.play("roll", 1.0, -4.0)
		if over_t > 1.4 and _overlay.get_child_count() == 0:
			_show_results()
	for p: Puff in active():
		p.tick(dt)
		if not p.alive:
			continue
		if p.ground and absf(p.vx) > 105.0 and tick_n % 7 == p.slot:
			dust(p.x - signf(p.vx) * 5.0, p.y, 1)
		if p.landed:
			dust(p.x, p.y, 5)
			Sfx.play("land", 1.0, -9.0, p.x)
		var tr: Array = _trail[p.slot]
		if tick_n % 2 == 0:
			tr.push_front(Vector2(p.x, p.y - 8.0))
			if tr.size() > 9:
				tr.pop_back()
		if p.zoom > 0.0 and tick_n % 3 == 0:
			_part(1, p.x, p.y - 8.0, 0.0, 0.0, 0.0, 0.25, Color(p.color, 0.45), 6.0)
		if p.local:
			if over:
				p.clear_input()
			elif p.bot or Cfg.autoplay:
				Bot.think(p, self)
			else:
				_read_input(p)
			p.step(dt, self)
		else:
			p.remote_step(dt)

	# three, two, one
	if tick_n in [1, 43, 85]:
		Sfx.play("count", 1.0, -4.0)
	elif tick_n == 127:
		Sfx.play("go", 1.0, -2.0)
		_punch = 0.6

	for id in projs.keys():
		var pr: Dictionary = projs[id]
		pr.t -= dt
		pr.vy += 620.0 * dt
		pr.x = fposmod(pr.x + pr.vx * dt, W)
		pr.y = fposmod(pr.y + pr.vy * dt, H)
		if pr.vy > 0.0 and (solid(floori(pr.x / T), floori((pr.y + 3.0) / T)) \
				or tile(floori(pr.x / T), floori((pr.y + 3.0) / T)) == Arenas.ONEWAY):
			pr.vy = -190.0
			pr.n += 1
		if pr.t <= 0.0 or pr.n > 4 or solid(floori(pr.x / T), floori(pr.y / T)):
			burst(pr.x, pr.y, Color("ffd166"), 3)
			projs.erase(id)

	var i := parts.size() - 1
	while i >= 0:
		var q: Dictionary = parts[i]
		q.t -= dt
		q.vy += q.g * dt
		q.x += q.vx * dt
		q.y += q.vy * dt
		if q.t <= 0.0:
			parts.remove_at(i)
		i -= 1

	# power-ups pop out of their crate and drop to the floor
	for id in items:
		var it: Dictionary = items[id]
		it.t -= dt
		var cx := floori(it.x / T)
		if it.rest:
			var under := tile(cx, floori((it.y + 9.0) / T))
			if not (is_solid(under) or under == Arenas.ONEWAY):
				it.rest = false
			continue
		it.vy = minf(it.vy + 700.0 * dt, 380.0)
		var nx: float = it.x + it.vx * dt
		if solid(floori((nx + signf(it.vx) * 6.0) / T), floori(it.y / T)):
			it.vx = -it.vx * 0.5
		else:
			it.x = fposmod(nx, W)
		var ny: float = it.y + it.vy * dt
		if it.vy > 0.0:
			var ty := floori((ny + 8.0) / T)
			var c := tile(floori(it.x / T), ty)
			if c == Arenas.THORN and ny + 4.0 > ty * T + 8.0:
				it.vy = -210.0
				it.vx = 70.0 * (1.0 if it.vx >= 0.0 else -1.0)
			elif (is_solid(c) or c == Arenas.ONEWAY) and it.y + 8.0 <= ty * T + 0.5:
				ny = ty * T - 8.0
				if it.vy > 130.0:
					it.vy = -it.vy * 0.35
					it.vx *= 0.6
				else:
					it.vy = 0.0
					it.vx = 0.0
					it.rest = true
					Sfx.play("tink", 1.0, -10.0, it.x)
		elif solid(floori(it.x / T), floori((ny - 8.0) / T)):
			it.vy = 0.0
			ny = it.y
		it.y = fposmod(ny, H)

	if auth and not over:
		if nav != null and not nav.ready:
			nav.work(3500)
		_rules(dt)
	_net_tick()


# ---------------------------------------------------------------- online
#
# Every side moves its own players and tells the others where they are,
# 30 times a second. The host keeps the rules: it decides stomps, pick-ups
# and scores from the positions it knows and sends the outcome as events.

## How many values each event carries at least, to reject broken ones.
const EVENT_SIZE := {"spawn": 4, "kill": 4, "hop": 3, "cap": 2, "crate": 5, "refill": 3, "break": 3,
	"regen": 3, "take": 3, "gem": 4, "gemtake": 3, "proj": 6, "projx": 2, "sc": 4, "end": 2}


func _net_tick() -> void:
	if not online or tick_n % 2 != 0:
		return
	var a := []
	for p: Puff in active():
		if p.local and p.alive:
			a.append([p.slot, snappedf(p.x, 0.1), snappedf(p.y, 0.1), roundf(p.vx), roundf(p.vy),
				(1 if p.facing > 0 else 0) | (2 if p.ground else 0)])
	if not a.is_empty():
		Net.send_all({"k": "p", "a": a})


func _owner(p: Puff) -> int:
	return Net.host_id if p.kind == Cfg.BOT else p.peer


func on_net(from: int, d: Dictionary) -> void:
	match str(d.get("k", "")):
		"p":
			var a = d.get("a")
			if not (a is Array):
				return
			for s in a:
				if not (s is Array) or s.size() < 6:
					continue
				var p: Puff = _player(s[0])
				if p == null or p.local or from != _owner(p):
					continue
				p.rx = clampf(float(s[1]), 0.0, W)
				p.ry = clampf(float(s[2]), 0.0, H)
				p.vx = clampf(float(s[3]), -400.0, 400.0)
				p.vy = clampf(float(s[4]), -800.0, 800.0)
				var f := int(s[5])
				p.facing = 1 if f & 1 else -1
				p.ground = f & 2 != 0
		"ev":
			var e = d.get("e")
			if auth or from != Net.host_id or not (e is Array) or e.is_empty():
				return
			var need: int = EVENT_SIZE.get(str(e[0]), 0)
			if need == 0 or e.size() < need:
				return
			if str(e[0]) == "sc" and not (e[1] is Array and e[2] is Array and e[1].size() >= 4 and e[2].size() >= 4):
				return
			apply(e)
		"rq":
			var e = d.get("e")
			if not auth or not (e is Array) or e.size() < 2:
				return
			# a guest may only ask things for its own puff
			var at := 3 if str(e[0]) == "bump" else 1
			if e.size() <= at:
				return
			var p: Puff = _player(e[at])
			if p != null and p.kind == Cfg.HUMAN and p.peer == from:
				_handle_request(e)


## Someone left the room: the host's computer takes over their puff.
func peer_left(id: int) -> void:
	for p: Puff in active():
		if p.kind == Cfg.HUMAN and p.peer == id:
			p.kind = Cfg.BOT
			p.bot = true
			p.peer = 0
			p.label += " (bot)"
			p.local = _is_local(p)
			p.rx = p.x
			p.ry = p.y


# ---------------------------------------------------------------- input

func _read_input(p: Puff) -> void:
	p.clear_input()
	if p.dev < 0:
		for d in [0, 1, 2, 3]:
			_read_dev(p, d)
		_read_touch(p)
	else:
		_read_dev(p, p.dev)
		if _touch_seen and p.slot == _first_human():
			_read_touch(p)


func _first_human() -> int:
	for p: Puff in active():
		if p.local and not p.bot:
			return p.slot
	return -1


func _key(k: int) -> bool:
	return Input.is_physical_key_pressed(k)


func _read_dev(p: Puff, d: int) -> void:
	match d:
		0:
			p.in_l = p.in_l or _key(KEY_A)
			p.in_r = p.in_r or _key(KEY_D)
			p.in_j = p.in_j or _key(KEY_W) or _key(KEY_SPACE)
			p.in_d = p.in_d or _key(KEY_S)
			p.in_a = p.in_a or _key(KEY_F) or _key(KEY_Q)
		1:
			p.in_l = p.in_l or _key(KEY_LEFT)
			p.in_r = p.in_r or _key(KEY_RIGHT)
			p.in_j = p.in_j or _key(KEY_UP)
			p.in_d = p.in_d or _key(KEY_DOWN)
			p.in_a = p.in_a or _key(KEY_SLASH) or _key(KEY_PERIOD) or _key(KEY_COMMA) or _key(KEY_SHIFT) \
				or _key(KEY_CTRL) or _key(KEY_ENTER) or _key(KEY_KP_0)
		2:
			p.in_l = p.in_l or _key(KEY_J)
			p.in_r = p.in_r or _key(KEY_L)
			p.in_j = p.in_j or _key(KEY_I)
			p.in_d = p.in_d or _key(KEY_K)
			p.in_a = p.in_a or _key(KEY_O) or _key(KEY_U)
		_:
			var j := d - 3
			var ax := Input.get_joy_axis(j, JOY_AXIS_LEFT_X)
			var ay := Input.get_joy_axis(j, JOY_AXIS_LEFT_Y)
			p.in_l = p.in_l or ax < -0.4 or Input.is_joy_button_pressed(j, JOY_BUTTON_DPAD_LEFT)
			p.in_r = p.in_r or ax > 0.4 or Input.is_joy_button_pressed(j, JOY_BUTTON_DPAD_RIGHT)
			p.in_d = p.in_d or ay > 0.6 or Input.is_joy_button_pressed(j, JOY_BUTTON_DPAD_DOWN)
			p.in_j = p.in_j or Input.is_joy_button_pressed(j, JOY_BUTTON_A)
			p.in_a = p.in_a or Input.is_joy_button_pressed(j, JOY_BUTTON_X) \
				or Input.is_joy_button_pressed(j, JOY_BUTTON_B)


func _read_touch(p: Puff) -> void:
	for pos: Vector2 in _touches.values():
		if pos.y < 150.0:
			continue
		if pos.x < 75.0:
			p.in_l = true
		elif pos.x < 160.0:
			p.in_r = true
		elif pos.x > 560.0:
			p.in_j = true
		elif pos.x > 470.0:
			p.in_a = true


## The back button of a phone opens the match menu.
func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST and not over and _overlay != null:
		_toggle_pause()


func _input(ev: InputEvent) -> void:
	if ev is InputEventScreenTouch:
		_touch_seen = true
		if ev.pressed:
			_touches[ev.index] = ev.position
			if ev.position.x > 600.0 and ev.position.y < 30.0 and not over:
				_toggle_pause()
		else:
			_touches.erase(ev.index)
	elif ev is InputEventScreenDrag:
		_touches[ev.index] = ev.position
	elif ev.is_action_pressed("ui_cancel") and not over:
		_toggle_pause()
		get_viewport().set_input_as_handled()


# ---------------------------------------------------------------- rules

## Something a player's own simulation noticed and the rule keeper decides.
func request(e: Array) -> void:
	if auth:
		_handle_request(e)
	else:
		_send_request(e)


func _send_request(e: Array) -> void:
	Net.send_host({"k": "rq", "e": e})


func _handle_request(e: Array) -> void:
	if over or e.size() < 2:
		return
	match str(e[0]):
		"die":
			var p: Puff = _player(e[1])
			if p != null and p.alive:
				_kill(p.slot, -1, BY_HAZARD)
		"throw":
			if e.size() < 5:
				return
			var p: Puff = _player(e[1])
			if p != null and p.alive and p.ammo > 0:
				_ev(["proj", _id(), p.slot, clampf(float(e[2]), 0.0, W), clampf(float(e[3]), 0.0, H),
					1 if float(e[4]) >= 0.0 else -1])
		"bump":
			if e.size() < 4:
				return
			var tx := clampi(int(e[1]), 0, Cfg.COLS - 1)
			var ty := clampi(int(e[2]), 0, Cfg.ROWS - 1)
			var by: Puff = _player(e[3])
			if by == null or not by.alive:
				return
			var c := tile(tx, ty)
			if not is_solid(c):
				return
			# whoever stands on a block that is hit from below is out
			for q: Puff in active():
				if q != by and q.alive and q.invuln <= 0.0 and absf(hd(q.y - ty * T)) < 3.0 \
						and absf(wd(q.x - (tx * T + 10.0))) < 15.0:
					_kill(q.slot, by.slot, BY_BUMP)
			if c == Arenas.CRATE:
				_ev(["crate", tx, ty, _id(), randi() % 4, by.facing])
				_timers.append({"t": 10.0, "e": ["refill", tx, ty]})
			elif c == Arenas.CRUMBLE:
				_ev(["break", tx, ty])
				_timers.append({"t": 8.0, "e": ["regen", tx, ty]})


func _player(v) -> Puff:
	var i := int(v)
	return players[i] if i >= 0 and i < 4 else null


func _id() -> int:
	_next_id += 1
	return _next_id


func _rules(dt: float) -> void:
	var ps := active()
	# stomps
	for a: Puff in ps:
		if not a.alive or a.vy < 40.0:
			continue
		for b: Puff in ps:
			if b == a or not b.alive or not a.alive or b.invuln > 0.0:
				continue
			var dy := hd(a.y - b.y)
			if absf(wd(a.x - b.x)) < 11.5 and dy > -17.0 and dy < -3.0 and a.vy > b.vy + 20.0:
				if b.hat:
					_ev(["cap", b.slot])
					_ev(["hop", a.slot, 300])
					if a.invuln <= 0.0:
						_kill(a.slot, b.slot, BY_CAP)
				else:
					_ev(["hop", a.slot, 330])
					_kill(b.slot, a.slot, BY_STOMP)

	# pick-ups
	for id in items.keys():
		var it: Dictionary = items[id]
		if it.t <= 0.0:
			_ev(["take", id, -1])
			continue
		for p: Puff in ps:
			if p.alive and absf(wd(p.x - it.x)) < 12.0 and absf(hd(p.y - 8.0 - it.y)) < 14.0:
				_ev(["take", id, p.slot])
				break
	for id in gems.keys():
		var ge: Dictionary = gems[id]
		ge.t -= dt
		if ge.t <= 0.0:
			_ev(["gemtake", id, -1])
			continue
		for p: Puff in ps:
			if p.alive and absf(wd(p.x - ge.x)) < 11.0 and absf(hd(p.y - 8.0 - ge.y)) < 13.0:
				scores[p.slot] += 1
				_ev(["gemtake", id, p.slot])
				_sync()
				break

	# seeds
	for id in projs.keys():
		var pr: Dictionary = projs[id]
		for p: Puff in ps:
			if p.alive and p.slot != pr.s and p.invuln <= 0.0 and absf(wd(p.x - pr.x)) < 9.0 \
					and hd(pr.y - p.y) < 2.0 and hd(pr.y - p.y) > -18.0:
				_ev(["projx", id])
				_kill(p.slot, pr.s, BY_SEED)
				break

	# delayed things
	var i := _timers.size() - 1
	while i >= 0:
		var tm: Dictionary = _timers[i]
		tm.t -= dt
		if tm.t <= 0.0:
			_timers.remove_at(i)
			var e: Array = tm.e
			if e[0] == "regen" and _someone_in(e[1], e[2]):
				_timers.append({"t": 0.5, "e": e})
			else:
				_ev(e)
		i -= 1

	for p: Puff in ps:
		if not p.alive and p.respawn_t >= 0.0:
			p.respawn_t -= dt
			if p.respawn_t < 0.0:
				var s := _pick_spawn()
				_ev(["spawn", p.slot, s.x, s.y])

	if mode == 2:
		_gem_t -= dt
		if _gem_t <= 0.0 and gems.size() < 5:
			_gem_t = 1.4
			_drop_gem()
	if mode == 3:
		time_left -= dt
		_sec -= dt
		if _sec <= 0.0:
			_sec = 1.0
			_sync()
	_check_win()


func _someone_in(tx: int, ty: int) -> bool:
	for p: Puff in active():
		if p.alive and absf(wd(p.x - (tx * T + 10.0))) < 16.0 and absf(hd(p.y - 8.0 - (ty * T + 10.0))) < 18.0:
			return true
	return false


func _pick_spawn() -> Vector2:
	var best: Vector2 = spawns[0]
	var bd := -1.0
	for s: Vector2 in spawns:
		var d := 1e9
		for p: Puff in active():
			if p.alive:
				d = minf(d, absf(wd(p.x - s.x)) + absf(hd(p.y - s.y)))
		d += randf() * 40.0
		if d > bd:
			bd = d
			best = s
	return best


func _drop_gem() -> void:
	for attempt in 30:
		var tx := randi() % Cfg.COLS
		var ty := randi() % (Cfg.ROWS - 1)
		var below := tile(tx, ty + 1)
		if tile(tx, ty) == Arenas.EMPTY and (is_solid(below) or below == Arenas.ONEWAY):
			_ev(["gem", _id(), tx * T + 10.0, ty * T + 10.0])
			return


func _kill(v: int, k: int, cause: int) -> void:
	var p: Puff = players[v]
	if p == null or not p.alive:
		return
	_ev(["kill", v, k, cause])
	match mode:
		0:
			lives[v] -= 1
			if k >= 0:
				scores[k] += 1
		1, 3:
			if k >= 0:
				scores[k] += 1
			else:
				scores[v] = maxi(0, scores[v] - 1)
		2:
			var lost := mini(3, scores[v])
			scores[v] -= lost
			for i in lost:
				_drop_gem()
	p.respawn_t = 1.6 if (mode != 0 or lives[v] > 0) else -1.0
	_sync()


func _sync() -> void:
	_ev(["sc", scores.duplicate(), lives.duplicate(), ceili(time_left)])


func _check_win() -> void:
	var ps := active()
	var w := -2
	match mode:
		0:
			var left_in := []
			for p: Puff in ps:
				if lives[p.slot] > 0:
					left_in.append(p.slot)
			if left_in.size() <= 1:
				w = left_in[0] if left_in.size() == 1 else -1
		1, 2:
			for p: Puff in ps:
				if scores[p.slot] >= goal:
					w = p.slot
		3:
			if time_left <= 0.0:
				var top := -1
				for p: Puff in ps:
					top = maxi(top, scores[p.slot])
				var who := []
				for p: Puff in ps:
					if scores[p.slot] == top:
						who.append(p.slot)
				w = who[0] if who.size() == 1 else -1
	if w != -2:
		_ev(["end", w])


## Decides an event: applies it here and tells everybody else.
func _ev(e: Array) -> void:
	apply(e)
	_send_event(e)


func _send_event(e: Array) -> void:
	if online:
		Net.send_all({"k": "ev", "e": e})


## Applies an event. Runs on every side, so it must not decide anything.
func apply(e: Array) -> void:
	match str(e[0]):
		"spawn":
			var p: Puff = _player(e[1])
			if p == null:
				return
			p.place(float(e[2]), float(e[3]))
			burst(p.x, p.y, p.color, 10)
			ring(p.x, p.y - 8.0, p.color, 30.0)
			_part(5, p.x, p.y, 0.0, 0.0, 0.0, 0.5, p.color)
			Sfx.play("spawn", 1.0, -8.0)
		"kill":
			var p: Puff = _player(e[1])
			if p == null:
				return
			p.alive = false
			kills += 1
			p.ammo = 0
			p.feather = false
			p.hat = false
			p.zoom = 0.0
			burst(p.x, p.y, p.color, 22)
			burst(p.x, p.y, Color.WHITE, 6)
			ring(p.x, p.y - 8.0, p.color, 46.0)
			dust(p.x, p.y, 6)
			shake(5.0)
			_punch = 1.0
			if not online:
				_freeze = 3
			_part(6, p.x, p.y, 0.0, -38.0, 0.0, 1.3, p.color, [p.facing, p.slot])
			if int(e[3]) == BY_STOMP:      # flattened for a moment
				_part(9, p.x, p.y, 0.0, 0.0, 0.0, 0.3, p.color, [p.facing, p.slot])
			Sfx.voice("waa", p.slot, p.x)
			Sfx.duck()
			for i in 8:
				var a := i * TAU / 8.0 + 0.3
				_part(7, p.x, p.y - 8.0, cos(a) * 260.0, sin(a) * 260.0, 0.0, 0.16, Color.WHITE)
			_wave = 0.0
			_wave_at = Vector2(p.x / W, (p.y - 8.0) / H)
			_trail[p.slot].clear()
			_streak[p.slot] = 0
			var by: Puff = _player(e[2])
			if by != null:
				by.joy = 1.3
				Sfx.voice("yay", by.slot, by.x, -5.0)
				_part(8, p.x, p.y - 26.0, 0.0, -14.0, 0.0, 0.75, by.color,
					[["BONK!", "SPLAT!", "POW!", "BOP!", "SQUISH!", "WHAM!"][kills % 6], randf_range(-0.3, 0.3)])
				if mode != 2:
					popup(p.x, p.y - 46.0, "+1", by.color.lightened(0.3))
				var why := int(e[3])
				if why != BY_STOMP:
					popup(p.x, p.y - 36.0, ["", "", "SEED SHOT", "BLOCK BUMP", "THORN CAP"][clampi(why, 0, 4)],
						Color("fff3c4"))
				_streak[by.slot] += 1
				var run: int = _streak[by.slot]
				if run >= 2:
					_call = ["DOUBLE STOMP", "TRIPLE STOMP", "UNSTOPPABLE", "LEGENDARY"][mini(run, 5) - 2]
					_call_t = 1.6
					_call_col = by.color
					Sfx.play("streak", 0.9 + run * 0.08, -3.0)
					Sfx.play("cheer", 1.0, -6.0)
				elif kills == 1:
					_call = "FIRST STOMP"
					_call_t = 1.4
					_call_col = by.color
			Sfx.play("stomp" if int(e[3]) == BY_STOMP else "out", 1.0, -2.0, p.x)
		"hop":
			var p: Puff = _player(e[1])
			if p != null:
				dust(p.x, p.y, 3)
			if p != null and p.local:
				p.vy = -float(e[2]) * (1.25 if p.in_j else 1.0)
				p.cut_ok = false
				p.air_jumps = 1
		"cap":
			var p: Puff = _player(e[1])
			if p != null:
				p.hat = false
				burst(p.x, p.y - 12.0, Color("d1dbea"), 8)
				Sfx.play("crack")
		"crate":
			_set_tile(int(e[1]), int(e[2]), Arenas.USED)
			# it hops out of the top, or drops out of the bottom when the top is blocked
			var side := -1.0 if e.size() > 5 and float(e[5]) < 0.0 else 1.0
			var blocked := solid(int(e[1]), int(e[2]) - 1)
			items[int(e[3])] = {"x": int(e[1]) * T + 10.0, "y": int(e[2]) * T + (29.0 if blocked else -9.0),
				"k": int(e[4]), "vx": side * 50.0, "vy": 0.0 if blocked else -235.0, "t": 14.0, "rest": false}
			burst(int(e[1]) * T + 10.0, int(e[2]) * T, Color("2ff3e0"), 8)
			ring(int(e[1]) * T + 10.0, int(e[2]) * T - 8.0, Color("2ff3e0"), 24.0)
			shake(1.5)
			Sfx.play("bump")
		"refill":
			if tile(int(e[1]), int(e[2])) == Arenas.USED:
				_set_tile(int(e[1]), int(e[2]), Arenas.CRATE)
		"break":
			_set_tile(int(e[1]), int(e[2]), Arenas.EMPTY)
			burst(int(e[1]) * T + 10.0, int(e[2]) * T + 14.0, th.tile.lerp(th.top, 0.35), 10)
			dust(int(e[1]) * T + 10.0, int(e[2]) * T + 12.0, 6)
			shake(2.0)
			Sfx.play("crack")
		"regen":
			if tile(int(e[1]), int(e[2])) == Arenas.EMPTY:
				_set_tile(int(e[1]), int(e[2]), Arenas.CRUMBLE)
		"take":
			var id := int(e[1])
			var p: Puff = _player(e[2])
			if not items.has(id):
				return
			if p == null:          # nobody came for it
				dust(items[id].x, items[id].y + 6.0, 5)
				items.erase(id)
				return
			match int(items[id].k):
				SEEDS:
					p.ammo = 5
				FEATHER:
					p.feather = true
					p.air_jumps = 1
				CAP:
					p.hat = true
				ZOOM:
					p.zoom = 10.0
			var kind := int(items[id].k)
			p.joy = 0.9
			Sfx.voice("ooh", p.slot, p.x)
			popup(p.x, p.y - 24.0, POWER_NAMES[kind], Art.POWER_COLORS[kind])
			ring(p.x, p.y - 8.0, Art.POWER_COLORS[kind], 30.0)
			items.erase(id)
			Sfx.play("pickup")
		"gem":
			gems[int(e[1])] = {"x": float(e[2]), "y": float(e[3]), "t": 14.0}
		"gemtake":
			if gems.has(int(e[1])):
				var ge: Dictionary = gems[int(e[1])]
				burst(ge.x, ge.y, Color("ff5d8f"), 7)
				var taker: Puff = _player(e[2])
				if taker != null:
					popup(ge.x, ge.y - 10.0, "+1", Color("ff9dbb"))
				gems.erase(int(e[1]))
				if int(e[2]) >= 0:
					Sfx.play("gem")
		"proj":
			var p: Puff = _player(e[2])
			if p == null:
				return
			p.ammo = maxi(0, p.ammo - 1)
			projs[int(e[1])] = {"s": p.slot, "x": float(e[3]), "y": float(e[4]),
				"vx": float(e[5]) * 230.0, "vy": -110.0, "t": 2.6, "n": 0}
			Sfx.play("throw")
		"projx":
			projs.erase(int(e[1]))
		"sc":
			var close := false
			for i in 4:
				if scores[i] != int(e[1][i]) or lives[i] != int(e[2][i]):
					_pop[i] = 1.0
				scores[i] = int(e[1][i])
				lives[i] = int(e[2][i])
				if players[i] != null and mode in [1, 2] and scores[i] >= goal - 1:
					close = true
			if mode == 0:
				var one_left := 0
				for q: Puff in active():
					if lives[q.slot] == 1:
						one_left += 1
				close = one_left >= active().size() - 1 and one_left > 0
			if mode == 3:
				close = float(e[3]) <= 15.0
			Sfx.tension(close and not over)
			if close and not _close and not over:
				Sfx.play("alarm", 1.0, -5.0)
				_call = ["LAST LIVES", "MATCH POINT", "MATCH POINT", "FINAL SECONDS"][mode]
				_call_t = 1.8
				_call_col = Color("ffd166")
			_close = close
			if not auth:
				time_left = float(e[3])
		"end":
			over = true
			over_t = 0.0
			winner = int(e[1])
			Sfx.tension(false)
			Sfx.muffle(true)
			Sfx.play("win")
			Sfx.play("cheer", 1.0, -3.0)
			if winner >= 0 and players[winner] != null:
				players[winner].joy = 30.0
			_punch = 1.0
			shake(6.0)
			for i in 90:
				_part(3, randf() * W, randf_range(-60.0, 0.0), randf_range(-30, 30), randf_range(40, 120), 60.0,
					randf_range(2.0, 4.0), Cfg.COLORS[i % 4].lightened(randf() * 0.4), randf() * TAU)
			Engine.time_scale = 0.35
			get_tree().create_timer(0.7, true, false, true).timeout.connect(func() -> void: Engine.time_scale = 1.0)


# ---------------------------------------------------------------- overlays

func _toggle_pause() -> void:
	if _overlay.get_child_count() > 0:
		_resume()
		return
	paused = _pauses_game()
	Sfx.muffle(true)
	var box := _panel("Paused" if paused else "Match menu")
	_button(box, "Resume", _resume).grab_focus()
	_button(box, "Leave match", func() -> void: left.emit())


func _pauses_game() -> bool:
	return not online


func _resume() -> void:
	paused = false
	Sfx.muffle(false)
	for c in _overlay.get_children():
		c.queue_free()
	_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE


func _panel(title: String) -> VBoxContainer:
	for c in _overlay.get_children():
		c.free()
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_overlay.add_child(center)
	var pc := PanelContainer.new()
	center.add_child(pc)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 5)
	pc.add_child(box)
	var l := Label.new()
	l.text = title
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.add_theme_font_size_override("font_size", 16)
	box.add_child(l)
	return box


func _button(box: Container, txt: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = txt
	b.custom_minimum_size = Vector2(170, 22)
	b.pressed.connect(cb)
	box.add_child(b)
	return b


## The podium is drawn by _draw_podium; this only adds the button under it.
func _show_results() -> void:
	paused = false
	for c in _overlay.get_children():
		c.free()
	var holder := VBoxContainer.new()
	holder.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	holder.alignment = BoxContainer.ALIGNMENT_END
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay.add_child(holder)
	var box := VBoxContainer.new()
	box.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	holder.add_child(box)
	var gap := Control.new()
	gap.custom_minimum_size = Vector2(0, 14)
	holder.add_child(gap)
	_results_buttons(box)


func _ranking() -> Array:
	var order := active()
	order.sort_custom(func(a: Puff, b: Puff) -> bool: return _rank(a) > _rank(b))
	return order


## The end of a match: everyone on a podium, the winner hopping on top.
func _draw_podium(n: Node2D) -> void:
	if not over or over_t < 1.2:
		return
	var t := over_t - 1.2
	var k := smoothstep(0.0, 0.5, t)
	n.draw_rect(Rect2(0, 0, W, H), Color(0.02, 0.03, 0.09, 0.66 * k))
	var order := _ranking()
	var won: bool = winner >= 0 and players[winner] != null
	var cx := W * 0.5 - (46.0 if order.size() == 4 else 0.0)
	var base := 246.0
	var xs := [0.0, -92.0, 92.0, 184.0]
	var hs := [58.0, 40.0, 28.0, 18.0]
	var title := "Draw!"
	var tcol := Color.WHITE
	if won:
		title = "%s wins!" % players[winner].label
		tcol = players[winner].color.lightened(0.45)
		var mid := Vector2(cx, base - 96.0)      # rays turn behind the winner
		for i in 12:
			var a := i * TAU / 12.0 + t * 0.35
			n.draw_colored_polygon(PackedVector2Array([mid, mid + Vector2(cos(a), sin(a)) * 300.0,
				mid + Vector2(cos(a + 0.14), sin(a + 0.14)) * 300.0]), Color(tcol, 0.09 * k))
	var drop := (1.0 - smoothstep(0.0, 0.35, t)) * -60.0
	Art.text(n, Vector2(0, 66.0 + drop + sin(t * 3.0) * 2.0), title, 28, Color(tcol, k), HORIZONTAL_ALIGNMENT_CENTER, W)
	for i in order.size():
		var p: Puff = order[i]
		var first := i == 0 and won
		var rise := smoothstep(0.0, 0.45, t - 0.15 * (order.size() - 1 - i))     # the winner comes up last
		var x: float = cx + xs[i]
		var hgt: float = (hs[i] if won else 30.0) * rise
		var r := Rect2(x - 38.0, base - hgt, 76.0, hgt + 2.0)
		Art.gradient(n, r, Color(p.color.darkened(0.2), rise), Color(p.color.darkened(0.7), rise))
		n.draw_rect(Rect2(r.position, Vector2(76.0, 3.0)), Color(p.color.lightened(0.4), rise))
		if won and hgt > 16.0:
			Art.text(n, Vector2(x - 38.0, base - hgt + 16.0), str(i + 1), 12, Color(1, 1, 1, 0.8 * rise),
				HORIZONTAL_ALIGNMENT_CENTER, 76.0)
		var hop := absf(sin(t * 7.0)) * 14.0 if first else 0.0
		var mood := 1 if first else (2 if won and i == order.size() - 1 and order.size() > 2 else 0)
		Art.puff(n, Vector2(x, base - hgt - hop), p.color, 1 if x <= cx else -1, 0.0, -260.0 if hop > 2.0 else 0.0,
			hop <= 2.0, false, false, rise, 2.3, 0.0, fmod(t + i * 0.7, 3.0) < 0.12, Vector2.ZERO, p.slot, mood)
		Art.text(n, Vector2(x - 50.0, base + 16.0), p.label, 10, Color(p.color.lightened(0.35), rise),
			HORIZONTAL_ALIGNMENT_CENTER, 100.0)
		Art.text(n, Vector2(x - 50.0, base + 28.0), _stat(p), 8, Color(1, 1, 1, 0.7 * rise),
			HORIZONTAL_ALIGNMENT_CENTER, 100.0)


func _bird(n: Node2D, at: Vector2, size: float, flap: float, col: Color) -> void:
	n.draw_polyline(PackedVector2Array([at + Vector2(-size, -flap * size * 0.7), at, at + Vector2(size, -flap * size * 0.7)]),
		col, 1.3, true)


## Life in the distance: every arena has something going on behind the fight.
func _draw_bg(n: Node2D) -> void:
	var dark := Color(th.sky_a.darkened(0.35), 0.6)
	var glow: Color = th.glow
	match int(th.style):
		0:      # forest: moths flutter by, and eyes blink in the dark
			for i in 5:
				var x := fposmod(clock * (14.0 + i * 5.0) + i * 173.0, W + 60.0) - 30.0
				var y := 60.0 + i * 37.0 + sin(clock * 1.7 + i) * 14.0
				_bird(n, Vector2(x, y), 4.0, sin(clock * 16.0 + i), dark)
			for i in 4:
				var open := fmod(clock * 0.23 + i * 0.61, 2.0)
				if open < 0.9 and fmod(open, 0.45) > 0.04:
					var e := Vector2(70.0 + i * 163.0, 150.0 + (i * 71) % 90)
					n.draw_circle(e, 1.6, Color(glow, 0.8))
					n.draw_circle(e + Vector2(6, 0), 1.6, Color(glow, 0.8))
		1:      # ice: shooting stars
			for i in 3:
				var f := fmod(clock * 0.31 + i * 0.37, 1.0) * 7.0
				if f < 1.0:
					var a := Vector2(120.0 + i * 190.0 + f * 150.0, 20.0 + i * 22.0 + f * 60.0)
					n.draw_line(a, a - Vector2(46.0, 18.0) * (1.0 - f * 0.5), Color(1, 1, 1, 0.7 * (1.0 - f)), 1.4, true)
					n.draw_circle(a, 1.6, Color(1, 1, 1, 1.0 - f))
		2:      # volcano: glowing rocks are thrown up far away
			for i in 4:
				var f := fmod(clock * (0.27 + i * 0.04) + i * 0.29, 1.0)
				var x0 := 110.0 + i * 140.0
				var at := Vector2(x0 + (f - 0.5) * (60.0 if i % 2 == 0 else -60.0), 300.0 - sin(f * PI) * (120.0 + i * 20.0))
				n.draw_circle(at, 2.4, Color(1.0, 0.6, 0.2, 0.85), true, -1.0, true)
				n.draw_circle(at, 5.0, Color(1.0, 0.4, 0.1, 0.2), true, -1.0, true)
		3:      # clouds: a flock passes, a balloon drifts
			var fx := fposmod(clock * 22.0, W + 240.0) - 120.0
			for i in 7:
				var o := Vector2(-absf(i - 3.0) * 11.0 + fx, 96.0 + (i - 3.0) * 7.0 + sin(clock + i) * 2.0)
				_bird(n, o, 4.5, sin(clock * 7.0 + i * 0.6), dark)
			var bx := W + 40.0 - fposmod(clock * 6.0, W + 80.0)
			var b := Vector2(bx, 190.0 + sin(clock * 0.5) * 8.0)
			n.draw_circle(b, 10.0, Color(th.deco, 0.75), true, -1.0, true)
			n.draw_colored_polygon(PackedVector2Array([b + Vector2(-8, 6), b + Vector2(8, 6), b + Vector2(2.5, 16), b + Vector2(-2.5, 16)]),
				Color(th.deco, 0.75))
			n.draw_rect(Rect2(b + Vector2(-2.5, 18), Vector2(5, 4)), dark)
			n.draw_arc(b, 10.0, -1.2, 1.2, 8, Color(1, 1, 1, 0.35), 1.5, true)
		4:      # ruins: birds wheel around the sun
			var sun := Vector2(th.orb.x * W, th.orb.y * H)
			for i in 5:
				var a := clock * (0.35 + i * 0.05) + i * 1.3
				_bird(n, sun + Vector2(cos(a) * (60.0 + i * 16.0), sin(a) * (22.0 + i * 6.0) - 30.0), 4.0 + i % 2,
					sin(clock * 5.0 + i), dark)
		5:      # city: traffic in the sky
			for i in 7:
				var dir := 1.0 if i % 2 == 0 else -1.0
				var x := fposmod(clock * (60.0 + i * 23.0) * dir + i * 97.0, W + 120.0) - 60.0
				var y := 70.0 + i * 24.0
				var c: Color = glow if i % 3 == 0 else th.top
				n.draw_line(Vector2(x, y), Vector2(x - dir * (26.0 + i * 3.0), y), Color(c, 0.3), 1.5)
				n.draw_circle(Vector2(x, y), 1.6, Color(c.lightened(0.5), 0.95))


func _results_buttons(box: VBoxContainer) -> void:
	if online and not auth:
		var l := Label.new()
		l.text = "Waiting for the host..."
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		box.add_child(l)
		_button(box, "Leave room", func() -> void: left.emit()).grab_focus()
	else:
		_button(box, "Back to the room" if online else "Continue", func() -> void: finished.emit()).grab_focus()


func _rank(p: Puff) -> int:
	var r := scores[p.slot] as int
	if mode == 0:
		r += lives[p.slot] * 1000
	if p.slot == winner:
		r += 1000000
	return r


func _stat(p: Puff) -> String:
	match mode:
		0:
			return "%d lives, %d stomps" % [maxi(0, lives[p.slot]), scores[p.slot]]
		2:
			return "%d / %d gems" % [scores[p.slot], goal]
		3:
			return "%d stomps" % scores[p.slot]
	return "%d / %d stomps" % [scores[p.slot], goal]


# ---------------------------------------------------------------- drawing

func _draw_tiles(n: Node2D) -> void:
	Art.grid(n, tiles, th)


## Calls `cb` for every place a thing at (x, y) shows up, counting the copies
## that peek in from the other side of the wrapping field.
func _wrapped(x: float, y: float, cb: Callable) -> void:
	for ox in [0.0, -W, W]:
		if x + ox < -14.0 or x + ox > W + 14.0:
			continue
		for oy in [0.0, -H, H]:
			if y + oy < -6.0 or y + oy > H + 22.0:
				continue
			cb.call(Vector2(x + ox, y + oy))


func _leader() -> int:
	if mode == 0:
		return -1
	var top := 0
	var who := -1
	for p: Puff in active():
		if scores[p.slot] > top:
			top = scores[p.slot]
			who = p.slot
		elif scores[p.slot] == top:
			who = -1
	return who


func _draw_fx(n: Node2D) -> void:
	# grass that sways, and leans away from feet
	for tf: Vector3 in _tufts:
		var bend := sin(clock * 2.2 + tf.x * 0.13) * 2.0
		for p: Puff in active():
			if p.alive and absf(p.y - tf.y) < 3.0 and absf(p.x - tf.x) < 12.0:
				bend += signf(tf.x - p.x + 0.01) * 4.0
		n.draw_line(Vector2(tf.x, tf.y + 1.0), Vector2(tf.x + bend, tf.y - tf.z), th.top, 1.4, true)
		n.draw_line(Vector2(tf.x + 2.0, tf.y + 1.0), Vector2(tf.x + 2.0 + bend * 0.7, tf.y - tf.z * 0.6),
			th.top.darkened(0.2), 1.2, true)
	var leader := _leader()
	for id in items:
		var it: Dictionary = items[id]
		if it.t > 3.0 or fmod(clock, 0.2) < 0.12:
			Art.power(n, Vector2(it.x, it.y), it.k, (clock + id) if it.rest else 0.0)
	for id in gems:
		var ge: Dictionary = gems[id]
		if ge.get("t", 9.0) > 2.5 or fmod(clock, 0.2) < 0.12:
			Art.gem(n, Vector2(ge.x, ge.y), clock + id)
	for id in projs:
		var pr: Dictionary = projs[id]
		n.draw_circle(Vector2(pr.x, pr.y), 3.2, Color("ffd166"), true, -1.0, true)
		n.draw_circle(Vector2(pr.x - 1, pr.y - 1), 1.3, Color("fff3c4"), true, -1.0, true)

	for q: Dictionary in parts:
		var f: float = clampf(q.t / q.t0, 0.0, 1.0)
		match int(q.k):
			1:
				n.draw_circle(Vector2(q.x, q.y), q.e * (1.6 - f * 0.6), Color(q.c, q.c.a * f), true, -1.0, true)
			3:
				n.draw_set_transform(Vector2(q.x, q.y), q.e + q.t * 6.0, Vector2(1.0, cos(q.t * 9.0 + q.e)))
				n.draw_rect(Rect2(-2.5, -1.5, 5, 3), Color(q.c, minf(1.0, q.t * 2.0)))
				n.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

	for p: Puff in active():
		if not p.alive:
			continue
		var a := 1.0
		if p.invuln > 0.0:
			a = 0.4 + 0.35 * absf(sin(clock * 18.0))
		# eyes follow the nearest other puff
		var look := Vector2.ZERO
		var best := 1e9
		var mood := 1 if p.joy > 0.0 else 0
		for o: Puff in active():
			if o != p and o.alive:
				var dv := Vector2(wd(o.x - p.x), hd(o.y - p.y))
				if dv.length() < best:
					best = dv.length()
					look = dv.normalized()
				# someone is coming down on its head
				if mood == 0 and dv.y < -10.0 and dv.y > -70.0 and absf(dv.x) < 20.0 and o.vy > 0.0 and p.invuln <= 0.0:
					mood = 2
		_wrapped(p.x, p.y, func(at: Vector2) -> void:
			if p.ground:
				n.draw_set_transform(at, 0.0, Vector2(1.0, 0.3))
				n.draw_circle(Vector2.ZERO, 8.0, Color(0, 0, 0.05, 0.3), true, -1.0, true)
				n.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
			if p.ground:      # a soft shadow keeps it on the floor
				n.draw_set_transform(at, 0.0, Vector2(1.0 + p.squash * 0.3, 0.3))
				n.draw_circle(Vector2.ZERO, 8.5, Color(0, 0, 0, 0.3 * a), true, -1.0, true)
				n.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
			Art.puff(n, at, p.color, p.facing, p.walk, p.vy, p.ground, p.hat, p.feather, a, 1.0, p.squash,
				p.blink < 0.0, look, p.slot, mood, p.facing * (TAU - p.spin) if p.spin > 0.0 else 0.0)
			for i in p.ammo:
				n.draw_circle(at + Vector2(-8 + i * 4, -26), 1.5, Color("ffd166"), true, -1.0, true)
			if p.slot == leader:
				var cy := -21.0 - (5.0 if p.hat else 0.0) + sin(clock * 4.0) * 0.8
				n.draw_colored_polygon(PackedVector2Array([at + Vector2(-5, cy), at + Vector2(-5, cy - 5),
					at + Vector2(-2.5, cy - 2.5), at + Vector2(0, cy - 6.5), at + Vector2(2.5, cy - 2.5),
					at + Vector2(5, cy - 5), at + Vector2(5, cy)]), Color("ffd447"))
				n.draw_line(at + Vector2(-5, cy), at + Vector2(5, cy), Color("fff3c4"), 1.2))

	for q: Dictionary in parts:
		if int(q.k) == 6:      # what is left of a stomped puff drifts up and away
			var f: float = clampf(q.t / q.t0, 0.0, 1.0)
			Art.puff(n, Vector2(q.x + sin(q.t * 7.0) * 3.0, q.y), q.c.lerp(Color.WHITE, 0.6), int(q.e[0]), 0.0, -200.0,
				false, false, false, f * 0.55, 1.0, 0.0, true, Vector2.ZERO, int(q.e[1]))
		if int(q.k) == 9:
			Art.puff(n, Vector2(q.x, q.y), q.c, int(q.e[0]), 0.0, 0.0, true, false, false,
				clampf(q.t / q.t0 * 2.0, 0.0, 1.0), 1.0, 2.6, false, Vector2.ZERO, int(q.e[1]), 2)
		if int(q.k) == 8:
			var f8: float = clampf(q.t / q.t0, 0.0, 1.0)
			var grow := 1.0 + 0.5 * sin(clampf((1.0 - f8) * 5.0, 0.0, 1.0) * PI) if f8 > 0.8 else 1.0
			Art.wham(n, Vector2(q.x, q.y), q.e[0], q.c, q.e[1], grow * smoothstep(1.0, 0.85, f8), smoothstep(0.0, 0.3, f8))
		if int(q.k) == 4:
			var f: float = clampf(q.t / q.t0, 0.0, 1.0)
			var grow := 1.0 + 0.5 * smoothstep(0.75, 1.0, f)
			Art.text(n, Vector2(q.x - 40.0, q.y), q.e, int(11 * grow), Color(q.c, minf(1.0, f * 3.0)),
				HORIZONTAL_ALIGNMENT_CENTER, 80.0)


## Everything that glows. This layer is added on top of the picture, so
## colours here make what is underneath brighter.
func _draw_lights(n: Node2D) -> void:
	var glow: Color = th.glow
	# the air: fireflies, snow, embers, motes or rain
	var kind: String = th.amb
	for a: Dictionary in _amb:
		var t: float = clock * a.z + a.s
		var pos := Vector2.ZERO
		match kind:
			"fireflies":
				pos = Vector2(a.x + sin(t * 0.7) * 26.0, a.y + cos(t * 0.5 + a.s) * 18.0)
				Fx.light(n, pos, 5.0 + 3.0 * a.z, Color(glow, 0.25 + 0.3 * absf(sin(t * 1.9))))
			"snow":
				pos = Vector2(fposmod(a.x + sin(t) * 14.0 + clock * 8.0, W), fposmod(a.y + clock * 26.0 * a.z, H))
				Fx.light(n, pos, 2.0 + 2.5 * a.z, Color(1, 1, 1, 0.5))
			"embers":
				pos = Vector2(fposmod(a.x + sin(t * 1.3) * 12.0, W), fposmod(a.y - clock * 34.0 * a.z, H))
				Fx.light(n, pos, 2.5 + 3.0 * a.z, Color(1.0, 0.5, 0.15, 0.3 + 0.3 * absf(sin(t * 3.0))))
			"rain":
				pos = Vector2(fposmod(a.x - clock * 30.0, W), fposmod(a.y + clock * 260.0 * a.z, H))
				n.draw_line(pos, pos + Vector2(-2.0, 14.0), Color(glow.lerp(th.top, a.z), 0.22), 1.0)
			_:
				pos = Vector2(fposmod(a.x + clock * 7.0 * a.z, W), a.y + sin(t * 0.4) * 10.0)
				Fx.light(n, pos, 3.0 + 4.0 * a.z, Color(glow, 0.14))

	# tiles that give off light
	for ty in Cfg.ROWS:
		for tx in Cfg.COLS:
			var c := tiles[ty * Cfg.COLS + tx]
			var mid := Vector2(tx * T + 10.0, ty * T + 10.0)
			if c == Arenas.CRATE:
				Fx.light(n, mid, 22.0, Color(0.18, 0.95, 0.88, 0.22 + 0.1 * sin(clock * 3.0 + tx)))
				var sh := fmod(clock * 0.9 + tx * 0.37, 3.0) * 30.0       # a glint slides across
				if sh > 7.0 and sh < 19.0:
					n.draw_line(Vector2(tx * T + sh, ty * T + 2.0), Vector2(tx * T + sh - 6.0, ty * T + 18.0), Color(1, 1, 1, 0.45), 2.5, true)
			elif c == Arenas.BOUNCE:
				Fx.light(n, mid + Vector2(0, -8), 20.0, Color(1.0, 0.25, 0.52, 0.3))
			elif c == Arenas.THORN:
				Fx.light(n, mid + Vector2(0, -2), 10.0, Color(1, 1, 1, 0.1))
			elif (c == Arenas.SOLID or c == Arenas.ONEWAY) and (tx + ty) % 2 == 0 and not is_solid(tile(tx, ty - 1)):
				# a pulse of light runs along the tops
				var run := maxf(0.0, sin(clock * 2.4 - tx * 0.45 + ty * 1.3))
				Fx.light(n, mid + Vector2(0, -10), 24.0, Color(th.top, 0.05 + 0.13 * run * run))

	# big soft blobs of light far in front, for depth
	for i in 7:
		var a: Dictionary = _amb[i]
		var bp := Vector2(fposmod(a.x + clock * 5.0 * a.z, W + 160.0) - 80.0, a.y + sin(clock * 0.3 + a.s) * 20.0)
		Fx.light(n, bp, 50.0 + 40.0 * a.z, Color(glow, 0.045))

	# the winner stands in a spotlight
	if over and winner >= 0 and players[winner] != null and players[winner].alive:
		var wp := Vector2(players[winner].x, players[winner].y)
		var k := smoothstep(0.0, 0.8, over_t)
		var gold := Color(1.0, 0.86, 0.45)
		n.draw_polygon(PackedVector2Array([wp + Vector2(-22, 0), wp + Vector2(22, 0), wp + Vector2(70, -H), wp + Vector2(-70, -H)]),
			PackedColorArray([Color(gold, 0.42 * k), Color(gold, 0.42 * k), Color(gold, 0.0), Color(gold, 0.0)]))
		Fx.light(n, wp + Vector2(0, -8), 60.0, Color(gold, 0.5 * k))

	for id in items:
		var it: Dictionary = items[id]
		Fx.light(n, Vector2(it.x, it.y), 24.0, Color(Art.POWER_COLORS[it.k], 0.4))
		for s in 3:      # sparkles circle a power-up
			var sa: float = clock * 2.5 + s * TAU / 3.0 + float(id)
			Fx.light(n, Vector2(it.x, it.y) + Vector2(cos(sa) * 11.0, sin(sa) * 5.0), 3.5, Color(1, 1, 1, 0.7))
	for id in gems:
		var ge: Dictionary = gems[id]
		Fx.light(n, Vector2(ge.x, ge.y), 18.0, Color(1.0, 0.36, 0.56, 0.45))
		var sp := fmod(clock * 1.3 + id * 0.37, 1.0)
		if sp < 0.25:
			var s := sin(sp / 0.25 * PI) * 6.0
			var at := Vector2(ge.x + 3.0, ge.y - 4.0)
			n.draw_line(at - Vector2(s, 0), at + Vector2(s, 0), Color(1, 1, 1, 0.8), 1.0)
			n.draw_line(at - Vector2(0, s), at + Vector2(0, s), Color(1, 1, 1, 0.8), 1.0)
	for id in projs:
		var pr: Dictionary = projs[id]
		Fx.light(n, Vector2(pr.x, pr.y), 14.0, Color(1.0, 0.82, 0.4, 0.6))
		n.draw_line(Vector2(pr.x, pr.y), Vector2(pr.x - pr.vx * 0.05, pr.y - pr.vy * 0.05), Color(1.0, 0.82, 0.4, 0.5), 2.0)

	for p: Puff in active():
		if not p.alive:
			continue
		# a ribbon of light behind anyone who moves fast
		var tr: Array = _trail[p.slot]
		var fast := clampf((Vector2(p.vx, p.vy).length() - 90.0) / 200.0, 0.0, 1.0)
		if fast > 0.0:
			for i in range(1, tr.size()):
				if tr[i].distance_to(tr[i - 1]) < 60.0:
					var f := 1.0 - float(i) / tr.size()
					n.draw_line(tr[i - 1], tr[i], Color(p.color, f * 0.5 * fast), 2.0 + 9.0 * f, true)
		_wrapped(p.x, p.y, func(at: Vector2) -> void:
			Fx.light(n, at + Vector2(0, -8), 26.0, Color(p.color, 0.22))
			if p.zoom > 0.0:
				Fx.light(n, at + Vector2(-p.facing * 10.0, -8), 20.0, Color(0.5, 0.97, 1.0, 0.4))
			if p.invuln > 0.0:
				n.draw_arc(at + Vector2(0, -8), 12.0 + sin(clock * 10.0), 0.0, TAU, 24, Color(1, 1, 1, 0.35), 1.2, true))

	for q: Dictionary in parts:
		var f: float = clampf(q.t / q.t0, 0.0, 1.0)
		var at := Vector2(q.x, q.y)
		match int(q.k):
			0:
				n.draw_line(at, at - Vector2(q.vx, q.vy) * 0.035, Color(q.c, f), 1.6)
				Fx.light(n, at, 6.0, Color(q.c, f * 0.6))
			2:
				var r: float = q.e * (1.0 - f * f)
				n.draw_arc(at, r, 0.0, TAU, 32, Color(q.c, f * 0.9), 1.0 + 2.5 * f, true)
				Fx.light(n, at, r * 1.4, Color(q.c, f * 0.35))
			7:
				n.draw_line(at, at - Vector2(q.vx, q.vy) * 0.05, Color(1, 1, 1, f), 2.5, true)
			5:
				var wd2 := 14.0 * f
				n.draw_polygon(PackedVector2Array([at + Vector2(-wd2, 0), at + Vector2(wd2, 0),
					at + Vector2(wd2 * 0.4, -H), at + Vector2(-wd2 * 0.4, -H)]),
					PackedColorArray([Color(q.c, f * 0.7), Color(q.c, f * 0.7), Color(q.c, 0), Color(q.c, 0)]))


func _draw_hud(n: Node2D) -> void:
	var ps := active()
	var wdt := 148.0
	var x0 := (W - ps.size() * (wdt + 6.0) + 6.0) * 0.5
	var i := 0
	for p: Puff in ps:
		var r := Rect2(x0 + i * (wdt + 6.0), 4, wdt, 20)
		var out: bool = mode == 0 and lives[p.slot] <= 0
		var pop: float = _pop[p.slot]
		_panel_box.border_color = p.color.lerp(Color.WHITE, pop * 0.7) if not out else Color("3a4270")
		n.draw_style_box(_panel_box, r.grow(pop * 1.5))
		Art.puff(n, r.position + Vector2(15, 17), p.color, 1, 0.0, 0.0, true, p.hat, p.feather,
			0.35 if out else 1.0, 0.8, pop * 0.6, not p.alive, Vector2.ZERO, p.slot, 1 if p.joy > 0.0 else 0)
		Art.text(n, r.position + Vector2(28, 14), p.label, 10, Color(1, 1, 1, 0.45 if out else 1.0))
		if mode == 0:
			var left: int = maxi(0, lives[p.slot])
			for l in mini(left, 5):
				n.draw_circle(r.position + Vector2(wdt - 10 - l * 8, 10), 2.8 + (pop * 1.5 if l == left - 1 else 0.0),
					p.color.lightened(0.25), true, -1.0, true)
			if left > 5:
				Art.text(n, r.position + Vector2(0, 14), "x%d" % left, 9, p.color.lightened(0.4),
					HORIZONTAL_ALIGNMENT_RIGHT, wdt - 52.0)
		else:
			var s := str(scores[p.slot]) if mode == 3 else "%d/%d" % [scores[p.slot], goal]
			Art.text(n, r.position + Vector2(0, 14 + pop), s, 10 + int(pop * 4.0), p.color.lightened(0.45),
				HORIZONTAL_ALIGNMENT_RIGHT, wdt - 8.0)
		i += 1
	if mode == 3:
		var tl := maxi(0, ceili(time_left))
		var hot := tl <= 10 and not over
		Art.text(n, Vector2(0, 44), "%d:%02d" % [tl / 60, tl % 60], 16 + (int(fmod(clock, 1.0) < 0.2) * 2 if hot else 0),
			Color("ff7a7a") if hot else Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER, W)
	var ct := tick_n / 60.0
	if ct < 2.9 and not over:
		var step := int(ct / 0.7)
		var f := fmod(ct, 0.7) / 0.7 if step < 3 else (ct - 2.1) / 0.8
		var txt: String = ["3", "2", "1", "STOMP!"][mini(step, 3)]
		var size := int(lerpf(96.0, 60.0, smoothstep(0.0, 0.35, f))) if step < 3 else int(lerpf(40.0, 64.0, smoothstep(0.0, 0.2, f)))
		var col: Color = Cfg.COLORS[step % 4].lightened(0.35) if step < 3 else Color("fff3c4")
		Art.text(n, Vector2(0, 180.0 + size * 0.35), txt, size, Color(col, 1.0 - smoothstep(0.6, 1.0, f)),
			HORIZONTAL_ALIGNMENT_CENTER, W)
	if _call_t > 0.0:
		var f := 1.0 - _call_t / 1.6
		var size := int(lerpf(46.0, 28.0, smoothstep(0.0, 0.12, f)))
		Art.text(n, Vector2(0, 128.0), _call, size, Color(_call_col.lightened(0.45), smoothstep(0.0, 0.3, _call_t)),
			HORIZONTAL_ALIGNMENT_CENTER, W)
	if _banner_t > 0.0:
		var a := clampf(_banner_t, 0.0, 1.0)
		var slide := (1.0 - smoothstep(2.0, 2.5, _banner_t)) * 1.0
		Art.text(n, Vector2(0, 78.0 - 10.0 * slide), _banner, 18, Color(1, 1, 1, a * slide), HORIZONTAL_ALIGNMENT_CENTER, W)
	if _touch_seen:
		var c := Color(1, 1, 1, 0.14)
		for b in [[38, "<"], [118, ">"], [515, "o"], [600, "^"]]:
			n.draw_circle(Vector2(b[0], 318), 26, c, true, -1.0, true)
			n.draw_arc(Vector2(b[0], 318), 26, 0.0, TAU, 32, Color(1, 1, 1, 0.3), 1.0, true)
			Art.text(n, Vector2(b[0] - 20, 323), b[1], 14, Color(1, 1, 1, 0.6), HORIZONTAL_ALIGNMENT_CENTER, 40)
		n.draw_rect(Rect2(612, 8, 4, 14), c)
		n.draw_rect(Rect2(620, 8, 4, 14), c)

extends Node2D
## One match. Rule outcomes are "events" (small arrays): the side that owns
## the rules decides them and everybody applies them the same way.

signal finished   # match is over and the player wants to go on
signal left       # player quit the match

const Bot := preload("res://scripts/bot.gd")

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

var _bg: Node2D
var _tl: Node2D
var _fx: Node2D
var _hud: Node2D
var _overlay: Control
var _touches := {}
var _touch_seen := false
var _stars: Array = []
var _banner := ""
var _banner_t := 0.0


func _ready() -> void:
	mode = cfg.mode
	goal = cfg.goal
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
		p.respawn_t = 0.7 + n * 0.2
		players[i] = p
		lives[i] = goal if mode == 0 else 0
		n += 1

	var rng := RandomNumberGenerator.new()
	rng.seed = 7 + cfg.arena
	for i in 40:
		_stars.append(Vector3(rng.randf() * W, rng.randf() * H * 0.75, rng.randf()))

	_bg = _layer(_draw_bg)
	_tl = _layer(_draw_tiles)
	_fx = _layer(_draw_fx)
	_hud = _layer(_draw_hud)
	var cl := CanvasLayer.new()
	add_child(cl)
	_overlay = Control.new()
	_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_overlay.theme = Art.theme()
	_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay.process_mode = Node.PROCESS_MODE_ALWAYS
	cl.add_child(_overlay)
	_banner = "%s  -  %s" % [arena.name, Cfg.MODES[mode].name]
	_banner_t = 2.5
	Sfx.music("battle")


## Whether this side moves the player: your own puff, and the bots on the host.
func _is_local(p: Puff) -> bool:
	if not online:
		return true
	if p.kind == Cfg.BOT:
		return auth
	return p.peer == Net.my_id


func _layer(cb: Callable) -> Node2D:
	var n := Node2D.new()
	add_child(n)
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


func burst(x: float, y: float, col: Color, n: int) -> void:
	for i in n:
		parts.append({"x": x, "y": y - 4.0, "vx": randf_range(-90, 90), "vy": randf_range(-160, -20),
			"t": randf_range(0.3, 0.6), "c": col})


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
	sim(dt)


func _process(dt: float) -> void:
	clock += dt
	_banner_t -= dt
	_fx.queue_redraw()
	_hud.queue_redraw()


## One simulation step. Also called directly by the self-test.
func sim(dt: float) -> void:
	tick_n += 1
	if over:
		over_t += dt
		if over_t > 1.4 and _overlay.get_child_count() == 0:
			_show_results()
	for p: Puff in active():
		p.tick(dt)
		if not p.alive:
			continue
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
		q.vy += 500.0 * dt
		q.x += q.vx * dt
		q.y += q.vy * dt
		if q.t <= 0.0:
			parts.remove_at(i)
		i -= 1

	if auth and not over:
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
			p.in_a = p.in_a or _key(KEY_SLASH) or _key(KEY_PERIOD)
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
				_ev(["crate", tx, ty, _id(), randi() % 4])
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
			burst(p.x, p.y, p.color, 8)
			Sfx.play("spawn")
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
			burst(p.x, p.y, p.color, 16)
			Sfx.play("stomp" if int(e[3]) == BY_STOMP else "out")
		"hop":
			var p: Puff = _player(e[1])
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
			items[int(e[3])] = {"x": int(e[1]) * T + 10.0, "y": int(e[2]) * T - 9.0, "k": int(e[4])}
			Sfx.play("pickup", 0.7)
		"refill":
			if tile(int(e[1]), int(e[2])) == Arenas.USED:
				_set_tile(int(e[1]), int(e[2]), Arenas.CRATE)
		"break":
			_set_tile(int(e[1]), int(e[2]), Arenas.EMPTY)
			burst(int(e[1]) * T + 10.0, int(e[2]) * T + 14.0, th.tile.lerp(th.top, 0.35), 10)
			Sfx.play("crack")
		"regen":
			if tile(int(e[1]), int(e[2])) == Arenas.EMPTY:
				_set_tile(int(e[1]), int(e[2]), Arenas.CRUMBLE)
		"take":
			var id := int(e[1])
			var p: Puff = _player(e[2])
			if p == null or not items.has(id):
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
			items.erase(id)
			Sfx.play("pickup")
		"gem":
			gems[int(e[1])] = {"x": float(e[2]), "y": float(e[3]), "t": 14.0}
		"gemtake":
			if gems.has(int(e[1])):
				var ge: Dictionary = gems[int(e[1])]
				burst(ge.x, ge.y, Color("ff5d8f"), 5)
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
			for i in 4:
				scores[i] = int(e[1][i])
				lives[i] = int(e[2][i])
			if not auth:
				time_left = float(e[3])
		"end":
			over = true
			over_t = 0.0
			winner = int(e[1])
			Sfx.music("")
			Sfx.play("win")


# ---------------------------------------------------------------- overlays

func _toggle_pause() -> void:
	if _overlay.get_child_count() > 0:
		_resume()
		return
	paused = _pauses_game()
	var box := _panel("Paused" if paused else "Match menu")
	_button(box, "Resume", _resume).grab_focus()
	_button(box, "Leave match", func() -> void: left.emit())


func _pauses_game() -> bool:
	return not online


func _resume() -> void:
	paused = false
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


func _show_results() -> void:
	paused = false
	var title := "Draw!"
	if winner >= 0 and players[winner] != null:
		title = "%s wins!" % players[winner].label
	var box := _panel(title)
	var order := active()
	order.sort_custom(func(a: Puff, b: Puff) -> bool: return _rank(a) > _rank(b))
	for p: Puff in order:
		var l := Label.new()
		l.text = "%s   %s" % [p.label, _stat(p)]
		l.add_theme_color_override("font_color", p.color.lightened(0.2))
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		box.add_child(l)
	_results_buttons(box)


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

func _draw_bg(n: Node2D) -> void:
	Art.gradient(n, Rect2(0, 0, W, H), th.sky_a, th.sky_b)
	for s: Vector3 in _stars:
		n.draw_circle(Vector2(s.x, s.y), 0.6 + s.z, Color(1, 1, 1, 0.15 + s.z * 0.35))
	var rng := RandomNumberGenerator.new()
	rng.seed = 99 + cfg.arena
	for layer in 2:
		var col: Color = th.deco.darkened(0.25 * (1 - layer))
		col.a = 0.55 + 0.3 * layer
		var pts := PackedVector2Array([Vector2(0, H)])
		var x := 0.0
		while x <= W + 40.0:
			pts.append(Vector2(x, H - 60.0 - layer * -30.0 - rng.randf() * 70.0))
			x += 40.0
		pts.append(Vector2(W, H))
		n.draw_colored_polygon(pts, col)


func _draw_tiles(n: Node2D) -> void:
	for ty in Cfg.ROWS:
		for tx in Cfg.COLS:
			var c := tiles[ty * Cfg.COLS + tx]
			if c != Arenas.EMPTY:
				Art.tile(n, c, tx, ty, th, ty > 0 and not is_solid(tile(tx, ty - 1)))


func _draw_fx(n: Node2D) -> void:
	for id in items:
		var it: Dictionary = items[id]
		Art.power(n, Vector2(it.x, it.y), it.k, clock + id)
	for id in gems:
		var ge: Dictionary = gems[id]
		Art.gem(n, Vector2(ge.x, ge.y), clock + id)
	for id in projs:
		var pr: Dictionary = projs[id]
		n.draw_circle(Vector2(pr.x, pr.y), 3.0, Color("ffd166"))
		n.draw_circle(Vector2(pr.x - 1, pr.y - 1), 1.2, Color("fff3c4"))
	for p: Puff in active():
		if not p.alive:
			continue
		var a := 1.0
		if p.invuln > 0.0:
			a = 0.35 + 0.35 * absf(sin(clock * 18.0))
		for ox in [0.0, -W, W]:
			if p.x + ox < -12.0 or p.x + ox > W + 12.0:
				continue
			for oy in [0.0, -H, H]:
				if p.y + oy < -4.0 or p.y + oy > H + 20.0:
					continue
				var at := Vector2(p.x + ox, p.y + oy)
				if p.zoom > 0.0:
					n.draw_line(at + Vector2(-p.facing * 9, -11), at + Vector2(-p.facing * 16, -11), Color("7df9ff"), 1.0)
					n.draw_line(at + Vector2(-p.facing * 9, -5), at + Vector2(-p.facing * 18, -5), Color("7df9ff"), 1.0)
				Art.puff(n, at, p.color, p.facing, p.walk, p.vy, p.ground, p.hat, p.feather, a)
				if p.ammo > 0:
					for i in p.ammo:
						n.draw_circle(at + Vector2(-8 + i * 4, -24), 1.4, Color("ffd166"))
	for q: Dictionary in parts:
		n.draw_rect(Rect2(q.x - 1.5, q.y - 1.5, 3, 3), Color(q.c, clampf(q.t * 3.0, 0.0, 1.0)))


func _draw_hud(n: Node2D) -> void:
	var ps := active()
	var wdt := 150.0
	var x0 := (W - ps.size() * (wdt + 6.0) + 6.0) * 0.5
	var i := 0
	for p: Puff in ps:
		var r := Rect2(x0 + i * (wdt + 6.0), 3, wdt, 18)
		n.draw_rect(r, Color(0.05, 0.07, 0.16, 0.72))
		n.draw_rect(Rect2(r.position, Vector2(3, 18)), p.color)
		var out: bool = mode == 0 and lives[p.slot] <= 0
		Art.puff(n, r.position + Vector2(14, 16), p.color, 1, 0.0, 0.0, true, p.hat, p.feather,
			0.35 if out else 1.0, 0.8)
		Art.text(n, r.position + Vector2(26, 13), p.label, 10, Color(1, 1, 1, 0.5 if out else 1.0))
		var s := ""
		match mode:
			0:
				s = "x%d" % maxi(0, lives[p.slot])
			3:
				s = str(scores[p.slot])
			_:
				s = "%d/%d" % [scores[p.slot], goal]
		Art.text(n, r.position + Vector2(0, 13), s, 10, p.color.lightened(0.4), HORIZONTAL_ALIGNMENT_RIGHT, wdt - 5.0)
		i += 1
	if mode == 3:
		var tl := maxi(0, ceili(time_left))
		Art.text(n, Vector2(0, 36), "%d:%02d" % [tl / 60, tl % 60], 14, Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER, W)
	if _banner_t > 0.0:
		Art.text(n, Vector2(0, 70), _banner, 16, Color(1, 1, 1, clampf(_banner_t, 0.0, 1.0)),
			HORIZONTAL_ALIGNMENT_CENTER, W)
	if _touch_seen:
		var c := Color(1, 1, 1, 0.16)
		for b in [[38, "<"], [118, ">"], [515, "o"], [600, "^"]]:
			n.draw_circle(Vector2(b[0], 318), 26, c)
			Art.text(n, Vector2(b[0] - 20, 323), b[1], 14, Color(1, 1, 1, 0.5), HORIZONTAL_ALIGNMENT_CENTER, 40)
		n.draw_rect(Rect2(612, 6, 4, 14), c)
		n.draw_rect(Rect2(620, 6, 4, 14), c)

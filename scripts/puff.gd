class_name Puff
extends RefCounted
## One player: state plus the movement simulation of whoever controls it.

const HW := 6.0      # half width
const HT := 16.0     # height
const T := 20.0
const GRAV := 900.0
const JUMP := 335.0
const RUN := 125.0
const MAX_FALL := 420.0

var slot := 0
var label := ""
var kind := 0
var dev := 0
var peer := 0
var local := true
var bot := false
var color := Color.WHITE

var x := 0.0
var y := 0.0
var vx := 0.0
var vy := 0.0
var facing := 1
var ground := false
var alive := false
var invuln := 0.0
var walk := 0.0

# powers
var ammo := 0
var feather := false
var hat := false
var zoom := 0.0

# movement helpers
var coyote := 0.0
var jbuf := 0.0
var drop_t := 0.0
var air_jumps := 0
var cut_ok := false
var on_ice := false
var throw_cd := 0.0
var dying := false
var ghost := false       # a trial run for route finding: no sound, no effects, no requests

# input of this tick
var in_l := false
var in_r := false
var in_j := false
var in_d := false
var in_a := false
var prev_j := false
var prev_a := false

# looks only
var squash := 0.0         # a spring: lands flat, wobbles back
var squash_v := 0.0
var spin := 0.0           # radians left of a flip
var joy := 0.0            # seconds of delight left
var landed := false
var blink := 0.0
var was_ground := false
var air_vy := 0.0

# remote players: where the owner last said they were
var rx := 0.0
var ry := 0.0

# host bookkeeping
var respawn_t := -1.0
var brain := {}


func place(px: float, py: float) -> void:
	x = px
	y = py
	rx = px
	ry = py
	vx = 0.0
	vy = 0.0
	alive = true
	dying = false
	invuln = 2.0
	ground = false
	ammo = 0
	feather = false
	hat = false
	zoom = 0.0
	air_jumps = 0
	drop_t = 0.0


func clear_input() -> void:
	in_l = false
	in_r = false
	in_j = false
	in_d = false
	in_a = false


## Timers that run for every player, local or not.
func tick(dt: float) -> void:
	invuln = maxf(0.0, invuln - dt)
	zoom = maxf(0.0, zoom - dt)
	if ground and absf(vx) > 10.0:
		walk += dt * 18.0
	landed = ground and not was_ground and air_vy > 150.0
	if landed:
		squash_v += 5.0 + air_vy * 0.012
	if was_ground and not ground and vy < -100.0:
		squash_v -= 5.0        # stretches as it takes off
	was_ground = ground
	if not ground:
		air_vy = vy
	squash_v += (-260.0 * squash - 13.0 * squash_v) * dt
	squash = clampf(squash + squash_v * dt, -0.7, 1.2)
	spin = maxf(0.0, spin - dt * 17.0)
	joy = maxf(0.0, joy - dt)
	blink -= dt
	if blink < -0.12:
		blink = randf_range(1.5, 4.5)


## Full movement step for a player this peer controls.
func step(dt: float, g) -> void:
	var jp := in_j and not prev_j
	var ap := in_a and not prev_a
	prev_j = in_j
	prev_a = in_a
	throw_cd = maxf(0.0, throw_cd - dt)
	drop_t = maxf(0.0, drop_t - dt)

	var dirx := int(in_r) - int(in_l)
	var top := RUN * (1.45 if zoom > 0.0 else 1.0)
	var acc := 900.0 * (0.16 if on_ice and ground else 1.0) * (1.0 if ground else 0.7)
	if dirx != 0:
		vx = move_toward(vx, dirx * top, acc * dt)
		facing = dirx
	else:
		vx = move_toward(vx, 0.0, acc * dt * (1.0 if ground else 0.35))

	coyote = 0.1 if ground else maxf(0.0, coyote - dt)
	jbuf = 0.12 if jp else maxf(0.0, jbuf - dt)
	if jbuf > 0.0:
		if in_d and ground and _oneway_below(g):
			drop_t = 0.2
			jbuf = 0.0
			coyote = 0.0
		elif coyote > 0.0:
			vy = -JUMP
			coyote = 0.0
			jbuf = 0.0
			cut_ok = true
			if not ghost:
				Sfx.play("jump", 1.0 + slot * 0.06, -8.0, x)
				if randf() < 0.4:
					Sfx.voice("hup", slot, x, -12.0)
		elif feather and air_jumps > 0:
			vy = -JUMP * 0.92
			air_jumps -= 1
			jbuf = 0.0
			cut_ok = true
			spin = TAU
			if not ghost:
				g.burst(x, y, Color.WHITE, 5)
				Sfx.play("jump", 1.4, -6.0, x)
	if cut_ok and not in_j and vy < -130.0:
		vy = -130.0
	vy = minf(vy + GRAV * dt, MAX_FALL)

	if ap and ammo == 0 and throw_cd <= 0.0 and not ghost and not bot and not Cfg.autoplay:
		throw_cd = 1.2
		g.no_seeds(self)
	elif ap and ammo > 0 and throw_cd <= 0.0 and not ghost:
		throw_cd = 0.35
		g.request(["throw", slot, snappedf(x + facing * 9.0, 0.1), snappedf(y - 9.0, 0.1), facing])

	# horizontal
	var nx := x + vx * dt
	if vx != 0.0:
		var s := signf(vx)
		var tx := floori((nx + s * HW) / T)
		for ty in range(floori((y - HT + 0.5) / T), floori((y - 0.5) / T) + 1):
			if g.solid(tx, ty):
				nx = (tx * T - HW - 0.01) if s > 0.0 else ((tx + 1) * T + HW + 0.01)
				vx = 0.0
				break
	x = nx

	# vertical
	var ny := y + vy * dt
	var x0 := floori((x - HW + 0.5) / T)
	var x1 := floori((x + HW - 0.5) / T)
	ground = false
	if vy >= 0.0:
		var ty := floori(ny / T)
		var topy := ty * T
		if y <= topy + 0.01:
			var bounce := false
			for tx in range(x0, x1 + 1):
				var c: int = g.tile(tx, ty)
				if g.is_solid(c) or (c == Arenas.ONEWAY and drop_t <= 0.0):
					ground = true
					if c == Arenas.BOUNCE:
						bounce = true
			if ground:
				ny = topy
				vy = 0.0
				air_jumps = 1
				on_ice = g.tile(floori(x / T), ty) == Arenas.ICE
				if bounce:
					vy = -540.0
					cut_ok = false
					ground = false
					if not ghost:
						g.burst(x, ny, Color("ff5d8f"), 6)
						Sfx.play("bounce", 1.0, -3.0, x)
	else:
		var ty := floori((ny - HT) / T)
		var hit := -1
		for tx in range(x0, x1 + 1):
			if g.solid(tx, ty):
				hit = tx
		var cx := floori(x / T)
		if hit != -1:
			if g.solid(cx, ty):
				hit = cx
			ny = (ty + 1) * T + HT + 0.01
			vy = 0.0
			if not ghost:
				Sfx.play("bump", 1.0, -5.0, x)
				g.request(["bump", posmod(hit, Cfg.COLS), posmod(ty, Cfg.ROWS), slot])
	y = ny

	x = fposmod(x, Cfg.W)
	y = fposmod(y, Cfg.H)

	if not dying and g.tile(floori(x / T), floori((y - 4.0) / T)) == Arenas.THORN:
		dying = true
		if not ghost:
			g.request(["die", slot])


func _oneway_below(g) -> bool:
	var ty := floori((y + 0.5) / T)
	var found := false
	for tx in range(floori((x - HW + 0.5) / T), floori((x + HW - 0.5) / T) + 1):
		var c: int = g.tile(tx, ty)
		if g.is_solid(c):
			return false
		if c == Arenas.ONEWAY:
			found = true
	return found


## Movement of a player someone else controls: glide to the reported spot.
func remote_step(dt: float) -> void:
	rx = fposmod(rx + vx * dt, Cfg.W)
	ry = fposmod(ry + vy * dt, Cfg.H)
	x = fposmod(x + (fposmod(rx - x + Cfg.W * 0.5, Cfg.W) - Cfg.W * 0.5) * 0.45, Cfg.W)
	y = fposmod(y + (fposmod(ry - y + Cfg.H * 0.5, Cfg.H) - Cfg.H * 0.5) * 0.45, Cfg.H)

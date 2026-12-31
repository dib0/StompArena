extends RefCounted
## Computer players. A bot presses the same five buttons a human does.
##
## What a bot does each tick, first thing that applies:
##   1. get out from under someone who is about to land on it
##   2. attack when an opponent is in range (hop on, drop on, bump from below)
##   3. follow a route (see nav.gd) to its goal: a gem, a power-up or an opponent
##   4. without a route, simply head for the goal
##
## Skill 0 (easy) skips 1, forgets the route half the time, hesitates and daydreams. Skill 1 (normal)
## does everything with a slower eye. Skill 2 (hard) also leads its target,
## goes for power-ups, bumps blocks under your feet and avoids thorn caps.

const T := 20.0
const Nav := preload("res://scripts/nav.gd")


static func think(p: Puff, g) -> void:
	p.clear_input()
	var b: Dictionary = p.brain
	var skill: int = b.get("skill", g.skill)    # a test can give one bot its own skill
	if p.ground:
		b.erase("air")
		b["hold"] = 0

	# easy bots daydream often, normal ones now and then, hard ones never
	if skill < 2:
		if b.get("idle", 0) > 0:
			b["idle"] -= 1
			return
		if p.ground and randf() < (0.006 if skill == 0 else 0.003):
			b["idle"] = (20 + randi() % 50) if skill == 0 else (12 + randi() % 20)

	var foe := _pick_foe(p, g, skill)
	var goal := _goal(p, g, foe, skill)
	_shoot(p, g, foe, skill)
	if skill > 0 and _dodge(p, g, skill):
		return
	if foe != null and not b.get("roam", false) and _attack(p, g, foe, skill):
		return
	# an easy bot only remembers the way some of the time
	var knows_way := true
	if skill == 0:
		b["way_t"] = b.get("way_t", 0) - 1
		if b["way_t"] <= 0:
			b["way_t"] = 180
			b["way"] = randf() < 0.5
		knows_way = b["way"]
	if knows_way and _travel(p, g, goal, skill):
		return
	_head_for(p, g, goal, skill)


static func _steer(p: Puff, dx: float, dead := 3.0) -> void:
	if dx > dead:
		p.in_r = true
	elif dx < -dead:
		p.in_l = true


static func _pick_foe(p: Puff, g, skill: int) -> Puff:
	var foe: Puff = null
	var best := 1e9
	for q: Puff in g.active():
		if q == p or not q.alive:
			continue
		var d: float = absf(g.wd(q.x - p.x)) + absf(q.y - p.y) * 1.5
		if skill > 0 and q.invuln > 0.4:
			d += 400.0
		if skill == 2 and q.hat and p.ammo == 0:
			d += 300.0
		if d < best:
			best = d
			foe = q
	return foe


## Where the bot wants to be.
static func _goal(p: Puff, g, foe: Puff, skill: int) -> Vector2:
	var b: Dictionary = p.brain
	# nothing happened for a while: roam, which breaks stalemates
	if b.get("kills", -1) != g.kills:
		b["kills"] = g.kills
		b["bore"] = 0
	b["bore"] = b.get("bore", 0) + 1
	b["roam"] = b["bore"] > 600
	if b["bore"] > 840:
		b["bore"] = 0

	var best := 1e9
	var goal := Vector2(-1, -1)
	if g.mode == 2:
		for id in g.gems:
			var ge: Dictionary = g.gems[id]
			var d: float = absf(g.wd(ge.x - p.x)) + absf(ge.y - p.y) * 1.5
			if d < best:
				best = d
				goal = Vector2(ge.x, ge.y + 6.0)
		if goal.x >= 0.0:
			return goal
	var reach: float = [70.0, 120.0, 150.0][skill]
	for id in g.items:
		var it: Dictionary = g.items[id]
		var d: float = absf(g.wd(it.x - p.x)) + absf(it.y - p.y) * 1.5
		if d < reach and d < best:
			best = d
			goal = Vector2(it.x, it.y + 8.0)
	if goal.x >= 0.0:
		return goal
	if foe != null and not b["roam"]:
		return Vector2(foe.x, foe.y)
	b["wt"] = b.get("wt", 0) - 1
	if b["wt"] <= 0:
		b["wt"] = 120 + randi() % 120
		b["wander"] = Vector2(randf_range(30.0, 610.0), randf_range(40.0, 340.0))
	return b["wander"]


static func _shoot(p: Puff, g, foe: Puff, skill: int) -> void:
	if p.ammo <= 0 or foe == null or foe.invuln > 0.0 or absf(foe.y - p.y) > 20.0:
		return
	var dx: float = g.wd(foe.x - p.x)
	if signf(dx) == float(p.facing) and absf(dx) < [90.0, 170.0, 260.0][skill] \
			and randf() < [0.03, 0.1, 0.35][skill]:
		p.in_a = not p.prev_a


## Step aside when somebody is coming down on top of the bot.
static func _dodge(p: Puff, g, skill: int) -> bool:
	if p.invuln > 0.0 or p.hat:
		return false
	var b: Dictionary = p.brain
	for q: Puff in g.active():
		if q == p or not q.alive:
			continue
		var dy: float = p.y - q.y            # positive: q is above
		var dx: float = g.wd(q.x - p.x)
		if dy > 8.0 and dy < 110.0 and absf(dx) < 20.0 + absf(q.vx) * 0.12 and q.vy > -80.0:
			# a normal bot notices only some of the time
			if skill == 1:
				if b.get("alert_t", 0) <= 0:
					b["alert_t"] = 40
					b["alert"] = randf() < 0.45
				b["alert_t"] -= 1
				if not b["alert"]:
					return false
			if skill == 2 and dy > 70.0:
				continue       # still far up: keep doing what you were doing
			var away := -signf(dx) if dx != 0.0 else float(p.facing)
			if g.solid(floori((p.x + away * 12.0) / T), floori((p.y - 6.0) / T)):
				away = -away
			_steer(p, away * 10.0)
			return true
	return false


static func _attack(p: Puff, g, foe: Puff, skill: int) -> bool:
	var b: Dictionary = p.brain
	var dx: float = g.wd(foe.x - p.x)
	var dy: float = foe.y - p.y              # positive: the foe is below
	if skill == 2 and foe.hat and p.ammo == 0:
		return false

	if not p.ground:
		if b.get("hold", 0) > 0:
			b["hold"] -= 1
			p.in_j = true
		if dy > 4.0 and absf(dx) < 95.0 and p.vy > -160.0:
			var lead: float = [0.0, 0.08, 0.14][skill] * (1.0 + dy / 120.0)
			var aim := dx + foe.vx * lead
			if skill < 2:      # a wobbly aim
				aim += sin(g.tick_n * 0.13 + p.slot) * (16.0 if skill == 0 else 8.0)
			_steer(p, aim, 2.0)
			return true
		if skill == 2 and p.feather and p.air_jumps > 0 and dy < -6.0 and dy > -70.0 and absf(dx) < 55.0 \
				and p.vy > 60.0:
			p.in_j = not p.prev_j
			b["hold"] = 10
			_steer(p, dx, 2.0)
			return true
		if b.get("hold", 0) > 0:
			_steer(p, dx, 2.0)
			return true
		return false

	if foe.invuln > 0.0:
		return false
	# same floor, close: hop on
	if absf(dy) < 14.0 and absf(dx) > 15.0 and absf(dx) < [48.0, 60.0, 64.0][skill]:
		if skill < 2 and randf() > (0.12 if skill == 0 else 0.4):     # hesitates
			_steer(p, dx)
			return true
		_steer(p, dx)
		p.in_j = true
		b["hold"] = 14 if absf(dx) > 36.0 else 4
		return true
	# the foe is below and near: go over the edge, or through the platform
	if dy > 16.0 and absf(dx) < 44.0:
		if absf(dx) > 5.0:
			_steer(p, dx)
			return true
		if g.tile(floori(p.x / T), floori((p.y + 0.5) / T)) == Arenas.ONEWAY:
			p.in_d = true
			p.in_j = not p.prev_j
			return true
	# the foe stands right above: knock the block out from under it
	if skill == 2 and foe.ground and dy < -30.0 and dy > -82.0 and absf(dx) < 9.0:
		var fx := floori(foe.x / T)
		var fy := floori((foe.y + 0.5) / T)
		if g.solid(fx, fy):
			var clear := true
			for ty in range(fy + 1, floori((p.y - Puff.HT) / T) + 1):
				if g.solid(fx, ty):
					clear = false
			if clear:
				p.in_j = true
				b["hold"] = 18
				return true
	return false


## Follows the route to the goal. False when there is none to follow.
static func _travel(p: Puff, g, goal: Vector2, skill: int) -> bool:
	var nav = g.nav
	var b: Dictionary = p.brain
	if nav == null or not nav.ready:
		return false
	if not p.ground:
		if not b.has("air"):
			return false
		var air: Dictionary = b["air"]
		_steer(p, g.wd(air.tx - p.x))
		if air.hold and p.vy < 0.0:
			p.in_j = true
		return true
	if b.get("lost", 0) > 0:
		b["lost"] -= 1
		return false

	var cur: int = nav.node_at(p.x, p.y)
	var want: int = nav.node_below(goal.x, goal.y)
	if cur < 0 or want < 0:
		return false
	if cur == want:
		_steer(p, g.wd(goal.x - p.x), 4.0)
		return true
	if b.get("plan_from", -1) != cur:
		b["plan_from"] = cur
		b["plan"] = nav.plan(cur)
		b["same"] = 0
	b["same"] = b.get("same", 0) + 1
	if b["same"] > 150:          # not getting anywhere: give the route a rest
		b["lost"] = 70
		b["plan_from"] = -1
		return false
	var e = b["plan"].first[want]
	if e == null:
		return false

	var off: float = g.wd(nav.center(cur) - p.x)
	var slack := 8.0
	match int(e[2]):
		Nav.WALK:
			_steer(p, g.wd(nav.center(e[0]) - p.x), 1.0)
		Nav.FALL:
			_steer(p, g.wd(e[3] - p.x))
			b["air"] = {"tx": e[3], "hold": false}
		Nav.JUMP:
			if absf(off) <= slack and absf(p.vx) < 75.0:
				p.in_j = true
				_steer(p, g.wd(e[3] - p.x))
				b["air"] = {"tx": e[3], "hold": true}
			elif absf(off) > slack:
				_steer(p, off, 1.0)
		Nav.DROP:
			if absf(off) <= slack:
				p.in_d = true
				p.in_j = not p.prev_j
				b["air"] = {"tx": e[3], "hold": false}
			else:
				_steer(p, off, 1.0)
	return true


## The simple way: walk towards the goal and jump at whatever is in the way.
static func _head_for(p: Puff, g, goal: Vector2, skill: int) -> void:
	var b: Dictionary = p.brain
	var dx: float = g.wd(goal.x - p.x)
	_steer(p, dx, 5.0)
	var dir := int(p.in_r) - int(p.in_l)
	var want_up := goal.y < p.y - 18.0
	if dir != 0 and absf(p.vx) < 8.0:
		b["stuck"] = b.get("stuck", 0) + 1
	else:
		b["stuck"] = 0
	if p.ground:
		if want_up and absf(dx) < 80.0 and randf() < [0.08, 0.2, 0.3][skill]:
			p.in_j = true
		elif dir != 0 and g.solid(floori((p.x + dir * 12.0) / T), floori((p.y - 6.0) / T)):
			p.in_j = true
		elif dir != 0 and skill > 0 \
				and g.tile(floori((p.x + dir * 15.0) / T), floori((p.y - 4.0) / T)) == Arenas.THORN:
			p.in_j = true
		elif goal.y > p.y + 18.0 and g.tile(floori(p.x / T), floori((p.y + 0.5) / T)) == Arenas.ONEWAY \
				and randf() < 0.1:
			p.in_d = true
			p.in_j = true
		elif b["stuck"] > 25 or randf() < (0.06 if b.get("roam", false) else 0.008):
			p.in_j = true
			b["stuck"] = 0
	else:
		if p.vy < 0.0 and want_up:
			p.in_j = true
		elif skill > 0 and p.feather and p.air_jumps > 0 and p.vy > 80.0 and want_up and randf() < 0.15:
			p.in_j = not p.prev_j

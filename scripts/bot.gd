extends RefCounted
## Computer players. A bot presses the same five buttons a human does.

const T := 20.0


static func think(p: Puff, g) -> void:
	p.clear_input()
	var b: Dictionary = p.brain

	# nearest opponent
	var foe: Puff = null
	var best := 1e9
	for q in g.players:
		if q == null or q == p or not q.alive:
			continue
		var d: float = absf(g.wd(q.x - p.x)) + absf(q.y - p.y) * 1.5
		if d < best:
			best = d
			foe = q

	# what to go for
	var tx := p.x
	var ty := p.y
	var has := false
	if g.mode == 2 and not g.gems.is_empty():
		var gd := 1e9
		for id in g.gems:
			var ge: Dictionary = g.gems[id]
			var d2: float = absf(g.wd(ge.x - p.x)) + absf(ge.y - p.y) * 1.5
			if d2 < gd:
				gd = d2
				tx = ge.x
				ty = ge.y + 6.0
				has = true
	if not has:
		for id in g.items:
			var it: Dictionary = g.items[id]
			if absf(g.wd(it.x - p.x)) + absf(it.y - p.y) < 110.0:
				tx = it.x
				ty = it.y + 6.0
				has = true
				break
	# nothing happened for a while: stop chasing and roam, which breaks stalemates
	if b.get("kills", -1) != g.kills:
		b.kills = g.kills
		b.bore = 0
	b.bore = b.get("bore", 0) + 1
	var roam: bool = b.bore > 540
	if b.bore > 760:
		b.bore = 0
	if roam and g.mode != 2:
		has = false
	if not has and foe != null and not roam:
		tx = foe.x
		ty = foe.y - 14.0
		has = true
	if not has:
		b.wt -= 1
		if b.wt <= 0:
			b.wt = 90 + randi() % 120
			b.wx = randf_range(40.0, 600.0)
		tx = b.wx

	var dx: float = g.wd(tx - p.x)
	var threat := false
	if foe != null and p.invuln <= 0.0 and not p.hat:
		var fx: float = g.wd(foe.x - p.x)
		if foe.y < p.y - 10.0 and foe.y > p.y - 90.0 and absf(fx) < 26.0 and foe.vy >= -40.0:
			threat = true
			if fx >= 0.0:
				p.in_l = true
			else:
				p.in_r = true
	if not threat:
		if dx > 5.0:
			p.in_r = true
		elif dx < -5.0:
			p.in_l = true

	var dir := int(p.in_r) - int(p.in_l)
	var want_up := ty < p.y - 18.0

	if dir != 0 and absf(p.vx) < 8.0:
		b.stuck += 1
	else:
		b.stuck = 0

	if p.ground:
		if want_up and absf(dx) < 80.0 and randf() < 0.2:
			p.in_j = true
		elif dir != 0 and g.solid(floori((p.x + dir * 12.0) / T), floori((p.y - 6.0) / T)):
			p.in_j = true
		elif dir != 0 and g.tile(floori((p.x + dir * 15.0) / T), floori((p.y - 4.0) / T)) == Arenas.THORN:
			p.in_j = true
		elif ty > p.y + 18.0 and g.tile(floori(p.x / T), floori((p.y + 0.5) / T)) == Arenas.ONEWAY \
				and randf() < 0.1:
			p.in_d = true
			p.in_j = true
		elif b.stuck > 25 or randf() < (0.06 if roam else 0.008):
			p.in_j = true
			b.stuck = 0
	else:
		if p.vy < 0.0 and (want_up or threat):
			p.in_j = true
		elif p.feather and p.air_jumps > 0 and p.vy > 80.0 and want_up and randf() < 0.15:
			p.in_j = not p.prev_j

	if p.ammo > 0 and foe != null and absf(foe.y - p.y) < 22.0:
		var fx2: float = g.wd(foe.x - p.x)
		if signf(fx2) == float(p.facing) and absf(fx2) < 220.0 and randf() < 0.08:
			p.in_a = not p.prev_a

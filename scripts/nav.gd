extends RefCounted
## Route finding for computer players.
##
## Every cell a puff can stand in is a node. Walking links neighbours. The
## other links (jumping, stepping off an edge, dropping through a thin
## platform) are found by trying them: a hidden puff runs the real movement
## code towards another platform and wherever it lands becomes a link. That
## way the routes always match what a puff can really do, bounce pads, ice,
## wrap-around and all.

enum { WALK, FALL, JUMP, DROP }

const T := 20.0
const REACH := 9        # tiles: how far sideways a link is tried

var g                    # the match
var ready := false
var nodes: Array = []    # Vector2i cell of each node
var edges: Array = []    # per node: Array of [to, cost in ticks, kind, steer-to x]
var _cell := PackedInt32Array()
var _plat := PackedInt32Array()
var _plats: Array = []
var _jobs: Array = []
var _at := 0
var _ghost := Puff.new()


func setup(game) -> void:
	g = game
	_cell.resize(Cfg.COLS * Cfg.ROWS)
	_cell.fill(-1)
	for ty in Cfg.ROWS:
		var run := -1
		for tx in Cfg.COLS:
			var c: int = g.tile(tx, ty)
			var below: int = g.tile(tx, ty + 1)
			if not g.is_solid(c) and c != Arenas.THORN and (g.is_solid(below) or below == Arenas.ONEWAY):
				if run == -1:
					run = _plats.size()
					_plats.append([])
				_cell[ty * Cfg.COLS + tx] = nodes.size()
				_plats[run].append(nodes.size())
				_plat.append(run)
				nodes.append(Vector2i(tx, ty))
				edges.append([])
			else:
				run = -1
	for a in nodes.size():
		var c: Vector2i = nodes[a]
		for d in [-1, 1]:
			var n := _cell[c.y * Cfg.COLS + posmod(c.x + d, Cfg.COLS)]
			if n >= 0:
				edges[a].append([n, 10, WALK, 0.0])
		for pl in _plats.size():
			if pl == _plat[a]:
				continue
			var best := -1
			var bd := 1e9
			for n in _plats[pl]:
				var d: float = absf(g.wd((nodes[n].x - c.x) * T))
				if d < bd:
					bd = d
					best = n
			if bd > REACH * T:
				continue
			_jobs.append([a, best, JUMP])
			_jobs.append([a, best, FALL])
			if g.tile(c.x, c.y + 1) == Arenas.ONEWAY and bd <= 4 * T:
				_jobs.append([a, best, DROP])
	_ghost.ghost = true


## Works through the trial runs for at most `usec` microseconds.
func work(usec: int) -> void:
	var stop := Time.get_ticks_usec() + usec
	while _at < _jobs.size():
		var j: Array = _jobs[_at]
		_at += 1
		_try(j[0], j[1], j[2])
		if Time.get_ticks_usec() > stop:
			return
	ready = true
	_jobs = []


func center(n: int) -> float:
	return nodes[n].x * T + 10.0


func node_at(x: float, y: float) -> int:
	return _cell[posmod(floori((y - 1.0) / T), Cfg.ROWS) * Cfg.COLS + posmod(floori(x / T), Cfg.COLS)]


## The node someone at (x, y) would fall onto.
func node_below(x: float, y: float) -> int:
	var tx := posmod(floori(x / T), Cfg.COLS)
	var ty := floori((y - 1.0) / T)
	for i in Cfg.ROWS:
		var n := _cell[posmod(ty + i, Cfg.ROWS) * Cfg.COLS + tx]
		if n >= 0:
			return n
	return -1


func _try(a: int, b: int, kind: int) -> void:
	var p := _ghost
	p.place(center(a), (nodes[a].y + 1) * T)
	p.invuln = 0.0
	p.ground = true
	p.coyote = 0.1
	p.jbuf = 0.0
	p.cut_ok = false
	p.on_ice = g.tile(nodes[a].x, nodes[a].y + 1) == Arenas.ICE
	p.prev_j = false
	var tx := center(b)
	var flown := false
	for i in 110:
		p.clear_input()
		var dx: float = g.wd(tx - p.x)
		if dx > 3.0:
			p.in_r = true
		elif dx < -3.0:
			p.in_l = true
		if kind == JUMP:
			p.in_j = i == 0 or p.vy < 0.0
		elif kind == DROP and i == 0:
			p.in_d = true
			p.in_j = true
		p.step(1.0 / 60.0, g)
		if p.dying:
			return
		if not p.ground:
			flown = true
		elif flown:
			var n := node_at(p.x, p.y)
			if n >= 0 and n != a and not (kind == FALL and _plat[n] == _plat[a]):
				for e: Array in edges[a]:
					if e[0] == n:
						if e[1] > i + 1 and e[2] != WALK:
							e[1] = i + 1
							e[2] = kind
							e[3] = tx
						return
				edges[a].append([n, i + 1, kind, tx])
			return
		elif i > 16:
			return


## Shortest routes from one node. Returns {"cost": per node, "first": the
## link to take first to get to each node (null when it cannot be reached)}.
func plan(from: int) -> Dictionary:
	var n := nodes.size()
	var cost := PackedInt32Array()
	cost.resize(n)
	cost.fill(1 << 30)
	var first: Array = []
	first.resize(n)
	cost[from] = 0
	var queue := [from]
	var queued := PackedByteArray()
	queued.resize(n)
	var head := 0
	while head < queue.size():
		var u: int = queue[head]
		head += 1
		queued[u] = 0
		for e: Array in edges[u]:
			var v: int = e[0]
			var c: int = cost[u] + e[1]
			if c < cost[v]:
				cost[v] = c
				first[v] = e if u == from else first[u]
				if queued[v] == 0:
					queued[v] = 1
					queue.append(v)
	return {"cost": cost, "first": first}

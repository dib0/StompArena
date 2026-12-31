extends Node
## Root of the game: switches between the menus and a match.

const UiScript := preload("res://scripts/ui.gd")
const GameScript := preload("res://scripts/game.gd")

var ui: Control
var game: Node2D


func _ready() -> void:
	ui = UiScript.new()
	ui.main = self
	add_child(ui)
	Net.message.connect(_on_net)
	Net.ended.connect(_on_net_ended)
	Net.peer_left.connect(func(id: int) -> void:
		if game != null:
			game.peer_left(id))
	var invite := _url_param("room")
	if invite != "":
		var server := _url_param("server")
		if server.begins_with("ws://") or server.begins_with("wss://"):
			Cfg.server_url = server
		ui.join_code = invite.to_upper().substr(0, 8)
		ui.show_screen("online")
	if "--selftest" in OS.get_cmdline_user_args():
		_selftest()
	elif "--skilltest" in OS.get_cmdline_user_args():
		_skilltest()
	elif "--demo" in OS.get_cmdline_user_args() or _url_param("demo") != "":
		_demo()
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--server="):
			Cfg.server_url = a.trim_prefix("--server=")
		if a.begins_with("--nettest="):
			_nettest(a.trim_prefix("--nettest="))
		if a.begins_with("--screen="):
			ui.show_screen(a.trim_prefix("--screen="))
		if a.begins_with("--shot="):
			_shot(a.trim_prefix("--shot="))


## Test hook: saves a picture of the screen after a few seconds and quits.
func _shot(path: String) -> void:
	var wait := 4.0
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--wait="):
			wait = float(arg.trim_prefix("--wait="))
	await get_tree().create_timer(wait).timeout
	get_viewport().get_texture().get_image().save_png(path)
	get_tree().quit()


## A value from the page address (web build only), for example ?room=ABCDE.
func _url_param(key: String) -> String:
	if not OS.has_feature("web"):
		return ""
	var v = JavaScriptBridge.eval("new URLSearchParams(location.search).get('%s') || ''" % key, true)
	return str(v).substr(0, 200) if v != null else ""


## Four computer players in a random arena, to look at.
func _demo() -> void:
	var slots := []
	for i in 4:
		slots.append({"kind": Cfg.BOT, "dev": 0, "name": Cfg.COLOR_NAMES[i], "peer": 0})
	var a := _url_param("demo")
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--arena="):
			a = arg.trim_prefix("--arena=")
	start_match({"arena": (int(a) if a.is_valid_int() else randi()) % Arenas.LIST.size(), "mode": 1,
		"goal": _demo_goal(), "skill": Cfg.difficulty, "slots": slots})


func start_match(cfg: Dictionary, online := false) -> void:
	_drop_game()
	game = GameScript.new()
	game.cfg = cfg
	game.online = online
	game.auth = not online or Net.is_host()
	game.finished.connect(_on_finished)
	game.left.connect(_on_left)
	ui.visible = false
	add_child(game)


func _drop_game() -> void:
	if game != null:
		game.queue_free()
		game = null


func _on_finished() -> void:
	var was_online: bool = game != null and game.online and Net.room != ""
	_drop_game()
	ui.visible = true
	if was_online:
		Net.lock(false)
		ui.show_screen("lobby")
	else:
		ui.show_screen("setup")


func _on_left() -> void:
	Net.leave()
	_drop_game()
	ui.visible = true
	ui.show_screen("menu")


func _on_net(from: int, d) -> void:
	if not (d is Dictionary):
		return
	var k := str(d.get("k", ""))
	if k == "start":
		if from == Net.host_id and not Net.is_host():
			var c := Cfg.sanitize_match(d.get("cfg"))
			if not c.is_empty():
				start_match(c, true)
	elif k == "lobby":
		if from == Net.host_id and not Net.is_host():
			if game != null:
				_drop_game()
				ui.visible = true
			ui.on_lobby(d)
	elif game != null:
		game.on_net(from, d)


func _on_net_ended(reason: String) -> void:
	_drop_game()
	ui.visible = true
	ui.status = reason
	ui.show_screen("online")


## Headless check: plays bot matches in every arena and mode as fast as it can.
func _selftest() -> void:
	var bad := Arenas.check()
	for b in bad:
		print("ARENA ERROR ", b)
	var fails := bad.size()
	for a in Arenas.LIST.size():
		for m in Cfg.MODES.size():
			var slots := []
			for i in 4:
				slots.append({"kind": Cfg.BOT, "dev": 0, "name": Cfg.COLOR_NAMES[i], "peer": 0})
			var goals := [3, 5, 6, 30]
			var g: Node2D = GameScript.new()
			g.cfg = {"arena": a, "mode": m, "goal": goals[m], "skill": (a + m) % 3, "slots": slots}
			g.set_physics_process(false)
			add_child(g)
			var steps := 0
			while not g.over and steps < 60 * 600:
				g.sim(1.0 / 60.0)
				steps += 1
			print("%-16s %-18s %-6s %s after %5.1f s  winner=%d scores=%s lives=%s links=%d" % [Arenas.LIST[a].name,
				Cfg.MODES[m].name, Cfg.DIFFICULTIES[g.skill], "ended" if g.over else "DID NOT END", steps / 60.0,
				g.winner, g.scores, g.lives, g.nav.edges.reduce(func(acc, e): return acc + e.size(), 0)])
			if not g.over:
				fails += 1
			g.free()
	# pressing throw with seeds must put a seed in the air
	var tg: Node2D = GameScript.new()
	tg.cfg = {"arena": 0, "mode": 1, "goal": 5, "skill": 1, "slots": [
		{"kind": Cfg.HUMAN, "dev": 1, "name": "A", "peer": 0}, {"kind": Cfg.HUMAN, "dev": 0, "name": "B", "peer": 0},
		{"kind": Cfg.OFF, "dev": 0, "name": "", "peer": 0}, {"kind": Cfg.OFF, "dev": 0, "name": "", "peer": 0}]}
	tg.set_physics_process(false)
	add_child(tg)
	for i in 200:
		tg.sim(1.0 / 60.0)
	var tp: Puff = tg.players[0]
	tp.ammo = 5
	tp.in_a = true
	tp.step(1.0 / 60.0, tg)
	var thrown: bool = tg.projs.size() == 1 and tp.ammo == 4
	print("throw: %s" % ("ok" if thrown else "NO SEED CAME OUT (alive=%s projs=%d)" % [tp.alive, tg.projs.size()]))
	if not thrown:
		fails += 1
	tg.free()
	print("SELFTEST %s" % ("OK" if fails == 0 else "FAILED (%d)" % fails))
	get_tree().quit(0 if fails == 0 else 1)


## Test hook for online play, with every puff played by the computer.
## "--nettest=host:N" creates a room, waits for N members and starts a match;
## "--nettest=CODE" joins that room. Both print the result and quit.
func _nettest(what: String) -> void:
	Cfg.autoplay = true
	Cfg.player_name = "Tester"
	var want := 0
	if what.begins_with("host"):
		want = int(what.get_slice(":", 1))
		Net.create("Host")
	else:
		Net.join(what, "Guest")
	Net.room_entered.connect(func() -> void: print("ROOM %s id=%d" % [Net.room, Net.my_id]))
	Net.ended.connect(func(r: String) -> void:
		print("NET ENDED: ", r)
		get_tree().quit(1))
	var started := false
	var waited := 0.0
	while true:
		await get_tree().process_frame
		waited += get_process_delta_time()
		if want > 0 and not started and Net.peers.size() >= want:
			started = true
			await get_tree().create_timer(0.5).timeout
			Cfg.arena = 0
			Cfg.mode = 1
			Cfg.goal = 0
			for sl: Dictionary in ui.room_slots:
				if sl.kind == Cfg.OFF:
					sl.kind = Cfg.BOT
					break
			ui.start_online()
		if game != null and game.over:
			await get_tree().create_timer(0.5).timeout
			var seen := []
			for p: Puff in game.active():
				seen.append("%s:%s" % [p.label, "local" if p.local else "remote"])
			print("RESULT winner=%d scores=%s players=%s" % [game.winner, game.scores, seen])
			await get_tree().create_timer(2.5 if want > 0 else 0.1).timeout
			get_tree().quit(0)
			return
		if waited > 150.0:
			print("NETTEST TIMEOUT")
			get_tree().quit(1)
			return


## Headless check of the difficulty levels: in every arena two bots of one
## skill play two bots of another for two minutes; prints the stomps of each side.
func _skilltest() -> void:
	for pair in [[2, 0], [2, 1], [1, 0]]:
		var total := [0, 0]
		for a in Arenas.LIST.size():
			var slots := []
			for i in 4:
				slots.append({"kind": Cfg.BOT, "dev": 0, "name": Cfg.COLOR_NAMES[i], "peer": 0})
			var g: Node2D = GameScript.new()
			g.cfg = {"arena": a, "mode": 3, "goal": 120, "skill": 1, "slots": slots}
			g.set_physics_process(false)
			add_child(g)
			for i in 4:
				g.players[i].brain["skill"] = pair[(i + a) % 2]
			while not g.over:
				g.sim(1.0 / 60.0)
			for i in 4:
				total[(i + a) % 2] += g.scores[i]
			g.free()
		print("SKILL %s %d  vs  %s %d" % [Cfg.DIFFICULTIES[pair[0]], total[0], Cfg.DIFFICULTIES[pair[1]], total[1]])
	get_tree().quit()


## `--goal=N` shortens a demo match, to get to the results quickly.
func _demo_goal() -> int:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--goal="):
			return maxi(1, int(arg.trim_prefix("--goal=")))
	return 20

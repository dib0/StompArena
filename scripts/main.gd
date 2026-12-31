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
	if "--selftest" in OS.get_cmdline_user_args():
		_selftest()
	elif "--demo" in OS.get_cmdline_user_args() or _url_param("demo") != "":
		_demo()
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--screen="):
			ui.show_screen(a.trim_prefix("--screen="))
		if a.begins_with("--shot="):
			_shot(a.trim_prefix("--shot="))


## Test hook: saves a picture of the screen after a few seconds and quits.
func _shot(path: String) -> void:
	await get_tree().create_timer(4.0).timeout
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
	start_match({"arena": (int(a) if a.is_valid_int() else randi()) % Arenas.LIST.size(), "mode": 2,
		"goal": 20, "slots": slots})


func start_match(cfg: Dictionary) -> void:
	_drop_game()
	game = GameScript.new()
	game.cfg = cfg
	game.finished.connect(_on_finished)
	game.left.connect(_on_left)
	ui.visible = false
	add_child(game)


func _drop_game() -> void:
	if game != null:
		game.queue_free()
		game = null


func _on_finished() -> void:
	_drop_game()
	ui.visible = true
	ui.show_screen("setup")


func _on_left() -> void:
	_drop_game()
	ui.visible = true
	ui.show_screen("menu")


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
			g.cfg = {"arena": a, "mode": m, "goal": goals[m], "slots": slots}
			g.set_physics_process(false)
			add_child(g)
			var steps := 0
			while not g.over and steps < 60 * 600:
				g.sim(1.0 / 60.0)
				steps += 1
			print("%-16s %-18s %s after %5.1f s  winner=%d scores=%s lives=%s" % [Arenas.LIST[a].name,
				Cfg.MODES[m].name, "ended" if g.over else "DID NOT END", steps / 60.0, g.winner, g.scores, g.lives])
			if not g.over:
				fails += 1
			g.free()
	print("SELFTEST %s" % ("OK" if fails == 0 else "FAILED (%d)" % fails))
	get_tree().quit(0 if fails == 0 else 1)

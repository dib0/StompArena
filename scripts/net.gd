extends Node
## Connection to the room server (server/relay.py). The server only relays:
## who is in the room and what they say to each other.

signal room_entered
signal peers_changed
signal peer_left(id: int)
signal message(from: int, data)
## The connection or the room is gone. `reason` is a sentence for the player.
signal ended(reason: String)

var ws: WebSocketPeer
var room := ""
var my_id := 0
var host_id := 0
var peers := {}          # id -> name, including me
var connecting := false

var _first := {}
var _wait := 0.0
var _ping := 0.0


func is_host() -> bool:
	return room != "" and my_id == host_id


## Where the room server is when the player did not fill one in: the same
## place the web page came from, or this computer for the desktop build.
func default_url() -> String:
	if OS.has_feature("web"):
		var origin = JavaScriptBridge.eval("location.protocol + '//' + location.host", true)
		if origin != null and str(origin).begins_with("http"):
			return "ws" + str(origin).trim_prefix("http") + "/ws"
	return "ws://localhost:8765/ws"


func url() -> String:
	return Cfg.server_url if Cfg.server_url.strip_edges() != "" else default_url()


func create(player: String) -> void:
	_open({"t": "create", "name": player})


func join(code: String, player: String) -> void:
	_open({"t": "join", "room": code.strip_edges().to_upper(), "name": player})


func _open(first: Dictionary) -> void:
	leave()
	ws = WebSocketPeer.new()
	var u := url()
	if not (u.begins_with("ws://") or u.begins_with("wss://")) or ws.connect_to_url(u) != OK:
		ws = null
		ended.emit("That server address does not work.")
		return
	_first = first
	_wait = 8.0
	connecting = true


func leave() -> void:
	if ws != null:
		ws.close()
	ws = null
	connecting = false
	room = ""
	my_id = 0
	host_id = 0
	peers = {}


func send_all(d) -> void:
	_send({"t": "msg", "to": 0, "d": d})


func send_to(id: int, d) -> void:
	_send({"t": "msg", "to": id, "d": d})


func send_host(d) -> void:
	send_to(host_id, d)


func lock(v: bool) -> void:
	_send({"t": "lock", "v": v})


func _send(obj: Dictionary) -> void:
	if ws != null and ws.get_ready_state() == WebSocketPeer.STATE_OPEN:
		ws.send_text(JSON.stringify(obj))


func _fail(reason: String) -> void:
	leave()
	ended.emit(reason)


func _process(dt: float) -> void:
	if ws == null:
		return
	ws.poll()
	var st := ws.get_ready_state()
	if st == WebSocketPeer.STATE_CONNECTING:
		_wait -= dt
		if _wait <= 0.0:
			_fail("Could not reach the room server.")
		return
	if st == WebSocketPeer.STATE_CLOSED or st == WebSocketPeer.STATE_CLOSING:
		_fail("Could not reach the room server." if connecting else "The connection to the room was lost.")
		return
	if not _first.is_empty():
		_send(_first)
		_first = {}
	_ping += dt
	if _ping > 20.0:
		_ping = 0.0
		_send({"t": "ping"})
	while ws != null and ws.get_available_packet_count() > 0:
		var txt := ws.get_packet().get_string_from_utf8()
		var m = JSON.parse_string(txt)
		if m is Dictionary:
			_on_message(m)


func _on_message(m: Dictionary) -> void:
	match str(m.get("t", "")):
		"room":
			connecting = false
			room = str(m.get("room", ""))
			my_id = int(m.get("id", 0))
			host_id = int(m.get("host", 0))
			peers = {}
			var list = m.get("peers", [])
			if list is Array:
				for p in list:
					if p is Array and p.size() >= 2:
						peers[int(p[0])] = Cfg.clean_name(str(p[1]))
			room_entered.emit()
			peers_changed.emit()
		"join":
			peers[int(m.get("id", 0))] = Cfg.clean_name(str(m.get("name", "")))
			peers_changed.emit()
		"leave":
			var id := int(m.get("id", 0))
			peers.erase(id)
			peer_left.emit(id)
			peers_changed.emit()
		"msg":
			if room != "":
				message.emit(int(m.get("from", 0)), m.get("d"))
		"closed":
			_fail(str(m.get("m", "The room closed.")))
		"error":
			_fail(str(m.get("m", "The room server refused.")))

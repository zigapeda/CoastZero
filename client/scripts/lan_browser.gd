extends VBoxContainer

signal join_requested(address: String)

const DEFAULT_PORT := 47800
const QUERY_INTERVAL_MS := 2000
const EXPIRY_MS := 6000

var _socket := PacketPeerUDP.new()
var _found := {}
var _next_query := 0
var _nonce := 0
var _port := DEFAULT_PORT
var _list := ItemList.new()
var _status := Label.new()
var _join := Button.new()
var _ports: SpinBox


func _ready() -> void:
	var title := Label.new()
	title.text = "LAN-Server"
	title.add_theme_font_size_override("font_size", 22)
	add_child(title)

	_list.custom_minimum_size.y = 70
	_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_list.item_selected.connect(func(_index: int) -> void: _join.disabled = false)
	_list.item_activated.connect(_join_item)
	add_child(_list)
	add_child(_status)

	var row := HBoxContainer.new()
	add_child(row)
	var port_label := Label.new()
	port_label.text = "UDP-Port"
	row.add_child(port_label)
	_ports = SpinBox.new()
	_ports.min_value = 1
	_ports.max_value = 65535
	_ports.value = DEFAULT_PORT
	_ports.value_changed.connect(func(value: float) -> void:
		_port = int(value)
		refresh())
	row.add_child(_ports)
	var search := Button.new()
	search.text = "Aktualisieren"
	search.pressed.connect(refresh)
	row.add_child(search)
	_join.text = "Auswahl beitreten"
	_join.disabled = true
	_join.pressed.connect(func() -> void: _join_item(_list.get_selected_items()[0]))
	row.add_child(_join)
	set_active(false)


func set_active(active: bool) -> void:
	set_process(active)
	if active:
		refresh()
	else:
		_socket.close()


func refresh() -> void:
	_found.clear()
	_next_query = 0
	_render()
	_status.text = "Suche nach Servern …"
	if not _socket.is_bound():
		if _socket.bind(0, "0.0.0.0") != OK:
			_status.text = "LAN-Suche konnte UDP-Socket nicht öffnen."
			set_process(false)
			return
		_socket.set_broadcast_enabled(true)
	set_process(true)


func _process(_delta: float) -> void:
	var now := Time.get_ticks_msec()
	var changed := false
	for i in mini(_socket.get_available_packet_count(), 128):
		var info := Net.parse(_socket.get_packet())
		var port := _socket.get_packet_port()
		if info.get("kind") != Net.SERVER_INFO or info.nonce != _nonce or port != _port:
			continue
		var ip := _socket.get_packet_ip().trim_prefix("::ffff:")
		var address := "%s:%d" % [ip, port]
		var line := "%s   %s   %s   %s" % [
			LevelData.TITLES.get(info.map, info.map),
			LevelData.MODE_TITLES[info.mode], places(info), address]
		if info.password:
			line += "   (Passwort)"
		changed = changed or _found.get(address, {}).get("line") != line
		_found[address] = {"line": line, "expires": now + EXPIRY_MS}
	for address: String in _found.keys():
		if _found[address].expires <= now:
			_found.erase(address)
			changed = true
	if changed:
		_render()
	if now >= _next_query:
		if _next_query != 0 and _found.is_empty():
			_status.text = "Kein LAN-Server auf UDP %d gefunden." % _port
		_nonce = randi()
		for ip: String in ["255.255.255.255", "127.0.0.1"]:
			if _socket.set_dest_address(ip, _port) == OK:
				_socket.put_packet(Net.discovery_query(_nonce))
		_next_query = now + QUERY_INTERVAL_MS


## Menschen und Plätze, dazu das Verhältnis der Bots.
static func places(info: Dictionary) -> String:
	var out := "%d/%d" % [info.players, info.capacity]
	return out + ("   Bots %d:%d" % [info.team_one, info.capacity - info.team_one] if info.bots else "   ohne Bots")


func _render() -> void:
	var selected := _list.get_selected_items()
	var address: String = _list.get_item_metadata(selected[0]) if not selected.is_empty() else ""
	_list.clear()
	_join.disabled = true
	var addresses := _found.keys()
	addresses.sort()
	for key: String in addresses:
		var index := _list.add_item(_found[key].line)
		_list.set_item_metadata(index, key)
		if key == address:
			_list.select(index)
			_join.disabled = false
	if not _found.is_empty():
		_status.text = "%d Server gefunden" % _found.size()


func _join_item(index: int) -> void:
	join_requested.emit(_list.get_item_metadata(index))

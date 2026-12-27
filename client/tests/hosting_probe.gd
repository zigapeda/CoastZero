extends SceneTree
## Durchläuft Startmenü, Hostprozess, LAN-Suche und Direktbeitritt.

const Browser = preload("res://scripts/lan_browser.gd")


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if not args.is_empty() and not ProjectSettings.load_resource_pack(args[0]):
		_fail("Testpaket konnte nicht geladen werden")
		return

	# Ein Update muss die alte Serverdatei am selben Pfad ersetzen.
	var server := "user://coastzero-server" + (".exe" if OS.get_name() == "Windows" else "")
	var versioned := "user://coastzero-server-alt"
	if not args.is_empty():
		for path: String in [server, versioned]:
			var stale := FileAccess.open(path, FileAccess.WRITE)
			stale.store_string("alt")
			stale.close()

	var menu: Node = load("res://menu.tscn").instantiate()
	root.add_child(menu)
	await menu._start_host("flusstal:back,coast:once")
	if menu._game == null:
		_fail(menu._message.text)
		return
	if not args.is_empty():
		var packed := "res://host_bins/%s.bin" % OS.get_name().to_lower()
		if FileAccess.get_sha256(server) != FileAccess.get_sha256(packed) or FileAccess.file_exists(versioned):
			_fail("Alte Serverdatei wurde nicht ersetzt")
			return

	var browser := Browser.new()
	root.add_child(browser)
	browser.set_active(true)
	var deadline := Time.get_ticks_msec() + 8000
	var address := "127.0.0.1:%d" % Browser.DEFAULT_PORT
	while Time.get_ticks_msec() < deadline:
		var listing: Dictionary = browser._found.get(address, {})
		if menu._game.connected and listing.get("line", "").contains("Flusstal   Gefecht   1/32   Bots 16:16"):
			break
		await create_timer(0.05).timeout
	if not menu._game.connected or not browser._found.get(address, {}).get("line", "").contains("Flusstal   Gefecht   1/32   Bots 16:16"):
		_fail("Host oder LAN-Eintrag fehlt")
		return

	var guest := Net.new()
	if not guest.open("localhost", Browser.DEFAULT_PORT):
		_fail("Hostname konnte nicht geöffnet werden")
		return
	deadline = Time.get_ticks_msec() + 4000
	var joined := false
	while Time.get_ticks_msec() < deadline and not joined:
		guest.send_hello(123, "Gast")
		await create_timer(0.1).timeout
		for msg: Dictionary in guest.receive():
			if msg.kind == Net.WELCOME and msg.nonce == 123:
				joined = true
				guest.send_bye(msg.session)
	guest.close()
	if not joined:
		_fail("Direktbeitritt per Hostname fehlgeschlagen")
		return

	menu._game.disconnect_now()
	var probe := PacketPeerUDP.new()
	deadline = Time.get_ticks_msec() + 2000
	while probe.bind(Browser.DEFAULT_PORT, "0.0.0.0") != OK:
		if Time.get_ticks_msec() >= deadline:
			_fail("Serverport nach Verlassen weiterhin belegt")
			return
		await create_timer(0.05).timeout
	await menu._start_host("coast")
	if menu._game != null or not menu._message.text.contains(str(Browser.DEFAULT_PORT)):
		_fail("Ein belegter Port muss den lokalen Serverstart ablehnen")
		return
	probe.close()
	print("CHECK OK Hosting, LAN-Suche, Direktbeitritt und Serverstopp")
	quit()


func _fail(reason: String) -> void:
	printerr("CHECK FAIL ", reason)
	quit(1)

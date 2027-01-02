extends "res://tests/gear_probe.gd"
## Misst im laufenden Spiel, was ein Bild kostet: je Grafikstufe Bildzeit, Grafikkarte, Prozessor, Zeichenaufrufe, Dreiecke.
## Aufruf: ... -- --connect=IP:PORT --class=rifle --input-test=perf

const SECS := 1.6


func _measure(what: String) -> void:
	await _wait(0.4)
	var view := get_viewport().get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(view, true)
	var times: Array[float] = []
	var gpu := 0.0
	var cpu := 0.0
	var script := 0.0
	var until := Time.get_ticks_msec() + int(SECS * 1000.0)
	var last := Time.get_ticks_usec()
	while Time.get_ticks_msec() < until:
		await get_tree().process_frame
		var now := Time.get_ticks_usec()
		times.append((now - last) / 1000.0)
		last = now
		gpu += RenderingServer.viewport_get_measured_render_time_gpu(view)
		cpu += RenderingServer.viewport_get_measured_render_time_cpu(view)
		script += Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0
	times.sort()
	var n := times.size()
	print("PERF %-22s bild %5.2f  p99 %5.2f  max %5.1f  gpu %5.2f  zeichnen %5.2f  aufrufe %5d  dreiecke %8d" % [what, times[n / 2], times[int(n * 0.99)], times[-1], gpu / n, cpu / n,
		RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME), RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME)])


func _run() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--shots="):
			_shots = arg.substr(8)
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0
	await _wait(6.0)
	game.pitch = -0.05
	var graphics: GDScript = game.hud.Graphics
	var was: int = graphics.quality
	for level in [2, 1, 0]:
		graphics.quality = level
		graphics.tune()
		await _measure(graphics.LEVELS[level].name)
		await _shot("stufe_%d" % level)
	game.hud.visible = false
	await _measure("Niedrig ohne HUD")
	game.hud.visible = true
	graphics.quality = was
	graphics.tune()
	_finish()

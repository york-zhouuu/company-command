extends SceneTree
## Run with a real viewport. Test uses its own save slot and leaves player saves alone.
const Screen = preload("res://station.tscn")
const Slot = preload("res://core/slot.gd")
var ui
var filename: String

func _initialize() -> void:
	call_deferred("play")

func click(code: String) -> void:
	var button = ui.controls[code]
	assert(button.visible and not button.disabled)
	for down in [true,false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = down
		event.position = button.get_global_rect().get_center()
		root.push_input(event,true)

func capture(stage: String) -> void:
	await process_frame
	if DisplayServer.get_name()!="headless":
		# Background windows may stop presenting frames on macOS.
		RenderingServer.force_draw(false)
		var target := OS.get_environment("STATION_PREVIEW_DIR")
		if not target.is_empty():
			assert(root.get_texture().get_image().save_png(target.path_join(stage+".png"))==OK)

func play() -> void:
	ui = Screen.instantiate()
	filename = "user://play-%s.save" % Crypto.new().generate_random_bytes(6).hex_encode()
	ui.slot = Slot.new(filename)
	root.add_child(ui)
	await process_frame
	await capture("brief")
	click("primary")
	assert(ui.game.session.phase=="running")
	await create_timer(1.0).timeout
	click("primary")
	var current = ui.game.session
	var frozen = current.clock.now
	assert(current.phase=="paused")
	ui.replace_view()
	await process_frame
	assert(ui.game.session == current)
	await create_timer(3.5).timeout
	assert(ui.game.session.clock.now == frozen and not ui.game.needs_estimate())
	assert(not ui.board.view.has("facts"))
	click("save")
	click("load")
	assert(ui.game.session.run != current.run and ui.game.session.battle == current.battle)
	assert(ui.game.session.phase=="paused" and ui.game.session.clock.now==frozen)
	click("primary")
	while ui.game.session.clock.now < 5000000:
		await process_frame
	click("close")
	await capture("orders")
	while ui.game.session.phase!="finished":
		await process_frame
	await process_frame
	assert(ui.board.view.facts.door.jam and ui.board.view.facts.radio.send)
	assert(ui.board.view.facts.team.x==672)
	ui.scrub.value = 6000000
	await process_frame
	await process_frame
	assert(ui.board.view.at==6000000 and ui.board.view.facts.round.x==360)
	await capture("review")
	click("primary")
	assert(ui.game.session.phase=="preparing" and ui.game.session.battle!=current.battle)
	click("variant")
	assert(ui.game.session.phase=="running")
	await create_timer(5.5).timeout
	assert(ui.game.commander().reports.back().text.contains("受阻"))
	assert(not ui.board.view.has("facts"))
	await capture("outage")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(filename))
	print("PASS interactive 20s session, pause + cached result, restore + gate, review scrub, restart")
	quit()

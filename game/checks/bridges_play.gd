extends SceneTree
## Exercise the actual default scene with mouse events and a controlled wall clock.
const Slot = preload("res://core/slot.gd")
const Field = preload("res://bridges/field.gd")
var wall := 0
var ui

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

func advance(at: int) -> void:
	wall += at-ui.game.session.clock.now
	await process_frame
	await process_frame
	assert(ui.board.view.at==at)

func capture(stage: String) -> void:
	await process_frame
	await process_frame
	var dir := OS.get_environment("BRIDGE_PREVIEW_DIR")
	if not dir.is_empty():
		RenderingServer.force_draw(false)
		assert(root.get_texture().get_image().save_png(dir.path_join(stage+".png"))==OK)

func play() -> void:
	ui = load(ProjectSettings.get_setting("application/run/main_scene")).instantiate()
	ui.device_time = func(): return wall
	var file := "user://bridge-check-%s.save" % Crypto.new().generate_random_bytes(6).hex_encode()
	ui.slot = Slot.new(file)
	root.add_child(ui)
	await process_frame
	await capture("setup")
	for variant in ["hold","north","south","late"]:
		click("primary")
		await advance(5000000)
		if variant=="north":
			click("north")
		elif variant=="south":
			click("south")
		await advance(7800000)
		assert(not ui.board.view.has("result") and not ui.board.view.has("losses"))
		if variant=="hold":
			await capture("fire")
			click("primary")
			click("save")
			var run: String = ui.game.session.run
			wall += 6000000
			click("load")
			assert(ui.game.session.run!=run and ui.game.session.phase=="paused")
			click("primary")
		if variant=="late":
			await advance(11000000)
			click("north")
		await advance(Field.END)
		var r: Dictionary = ui.board.view.result
		print("window ",variant," ",r)
		assert(r.down[0]>0 and r.down[1]>0 and r.held==(variant=="north"))
		if variant in ["hold","north"]:
			await capture(variant)
		if variant=="hold":
			var fallen: Array=ui.board.view.losses.filter(func(e): return e.hp==0)
			var red=fallen.filter(func(e): return e.id not in Field.BLUE).front()
			var blue=fallen.filter(func(e): return e.id in Field.BLUE).front()
			click("enemy")
			await capture("red")
			assert(ui.board.view.at==red.at and ui.board.view.markers[red.id].hp==0)
			click("ally")
			await capture("blue")
			assert(ui.board.view.at==blue.at and ui.board.view.markers[blue.id].hp==0)
			click("radio")
			await capture("inbox")
			assert(not ui.board.view.has("result") and ui.board.view.markers[blue.id].hp>0)
			click("people")
			await capture("people")
			assert(ui.board.view.people.size()==6)
			ui.scrub.value = blue.at+ui.game.DELAY
			click("radio")
			await process_frame
			assert(ui.board.view.markers[blue.id].hp==0)
		click("primary")
		await process_frame
	for i in [1,2,3]:
		click("drill")
		click("primary")
		await advance(5000000)
		click("north")
		await advance(Field.END)
		click("people")
		await process_frame
		var orders: Array=ui.board.view.people.back().orders
		assert(orders.size()==2 and orders.back().has("origin")==(i==1))
		assert((orders.back().choice=="wait")==(i==3))
		print("window ",Field.MODES[i]," ",orders.back().at," ",ui.board.view.result)
		await capture("order"+str(i))
		click("primary")
		await process_frame
	click("drill")
	click("watch")
	click("attack")
	click("primary")
	await advance(5000000)
	click("south")
	await advance(Field.END)
	var mirror: Dictionary = ui.board.view.result
	print("window mirror ",mirror)
	assert(mirror.held and mirror.down[0]>0 and mirror.down[1]>0)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(file))
	print("PASS default playable battle, real controls, pause/save/load, deaths, reports and replay")
	quit()

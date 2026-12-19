extends "res://checks/play.gd"
## Actual window and mouse events. Supply device timestamps for identical inputs
## even when a background macOS window stops presenting frames.
const S = 1000000
var wall := 0

func shot(stage: String) -> void:
	await capture(stage)

func until(t: int) -> void:
	wall += t-ui.game.session.clock.now
	await process_frame
	await process_frame
	assert(ui.game.session.clock.now==t)

func play() -> void:
	ui = Screen.instantiate()
	ui.device_time = func(): return wall
	var path := "user://observe-%s.save" % Crypto.new().generate_random_bytes(6).hex_encode()
	ui.watch_slot = Slot.new(path)
	root.add_child(ui)
	await process_frame
	click("observe")
	await process_frame
	await shot("setup")
	var baseline: Dictionary
	for variant in ["watch","list","forced","relief"]:
		if variant=="list" or variant=="relief":
			click("priority")
		if variant=="forced" or variant=="relief":
			click("interrupt")
		await process_frame
		click("primary")
		assert(ui.game.session.phase=="running")
		await until(3150000)
		if variant=="list":
			click("primary")
			var before=ui.game.session
			var now=before.clock.now
			ui.replace_view()
			await process_frame
			click("save")
			click("load")
			assert(ui.game.session.run!=before.run and ui.game.session.clock.now==now)
			assert(not ui.board.view.has("audit"))
			click("primary")
		await until(4150000)
		assert(not ui.board.view.has("facts") and not ui.board.view.has("audit"))
		await shot(variant+"-live")
		if variant=="relief":
			click("move")
			click("open")
			await until(5500000)
			click("verify")
		await until(20000000)
		var view: Dictionary=ui.game.review(20000000)
		if variant=="watch":
			baseline = view.audit
		var first: Array = view.reports.filter(func(e): return e.get("field")=="door")
		print(variant," first=",first.front().at," list=",view.audit.finished,
			" breaks=",view.audit.people.platform.interrupts.size()," team=",view.facts.team.x,
			" send=",view.facts.radio.send)
		if variant=="relief":
			assert(view.facts.team.x==672 and view.facts.radio.send)
		else:
			assert(view.facts.team.blocked and view.facts.radio.send)
		click("drop")
		await process_frame
		await process_frame
		assert(ui.board.view.at==3*S)
		await shot(variant+"-drop")
		click("receipt")
		await process_frame
		await process_frame
		assert(ui.board.view.at==first.front().at)
		click("context")
		await process_frame
		if variant=="watch":
			await shot("materials")
		click("scene")
		ui.scrub.value = 20*S
		await process_frame
		await process_frame
		if variant=="relief":
			await shot("relief")
		click("primary")
		await process_frame
	await presentation(baseline)
	await inquiries()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path+".previous"))
	print("PASS interactive watch, list, forced attention, reload, review and player intervention")
	quit()

func presentation(baseline: Dictionary) -> void:
	for mode in ["mute","camera","screen"]:
		var original := AudioServer.is_bus_mute(0)
		if mode=="mute":
			AudioServer.set_bus_mute(0,true)
		if mode=="screen":
			click("screen")
		click("primary")
		await until(2500000)
		if mode=="camera":
			ui.board.position = Vector2(-1400,0)
		await until(4*S)
		ui.board.position = Vector2.ZERO
		AudioServer.set_bus_mute(0,original)
		await until(20*S)
		if mode=="screen":
			click("drop")
			await process_frame
			await shot("clear-sight")
			assert(ui.board.view.audit.people.west.recalls.back().kind=="视觉")
		else:
			assert(ui.game.review(20*S).audit==baseline)
		print("presentation ",mode," checked")
		click("primary")
		await process_frame

func inquiries() -> void:
	click("screen")
	click("priority")
	for mode in ["recall","read","look"]:
		# Comparison input belongs to the role, not to the player's controls.
		ui.game.watch.work.choice = mode
		click("primary")
		await until(2500000)
		click("ask")
		await until(4050000)
		click("move")
		click("open")
		await until(4150000)
		if mode=="read":
			click("primary")
			click("save")
			ui.parts.indexed_memory = false
			click("load")
			assert(ui.game.watch.work.state.reading==650000 and not ui.board.view.has("audit"))
			await shot("paused-read")
			click("primary")
			ui.parts.indexed_memory = true
		await until(20*S)
		var row: Dictionary = ui.game.review(5*S).audit.people.platform
		print("response ",mode," ",row.attempts.back().text)
		ui.scrub.value = 5*S
		click("context")
		await process_frame
		await shot("reply-"+mode)
		click("primary")
		await process_frame

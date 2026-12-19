extends "res://checks/bridges_play.gd"

func play() -> void:
	ui=load(ProjectSettings.get_setting("application/run/main_scene")).instantiate()
	ui.device_time=func():return wall
	root.add_child(ui)
	await process_frame
	var early:=true
	for index in [7,8,9,10,11,12,12]:
		if index==12:
			var key:=InputEventKey.new()
			key.keycode=KEY_J
			key.pressed=true
			root.push_input(key,true)
			key.pressed=false
			root.push_input(key,true)
		for j in ui.Drills.LABELS.size():
			if ui.game.config.get("drill",0)==index: break
			click("scenario")
		assert(ui.game.config.get("drill",0)==index)
		click("primary")
		await advance(1700000 if index==12 and early else 5000000)
		if index==12 and early: early=false
		click("entrust")
		await advance(Field.END)
		var v:Dictionary=ui.board.view
		assert(v.result.down.min()>0 and v.losses.all(func(l):return not l.by.is_empty()))
		click("timeline")
		assert(ui.board.page=="timeline" and not ui.board.view.timeline.is_empty())
		assert(ui.board.view.timeline.any(func(e):return e.phase=="assigned"))
		print("drill ",index," result ",v.result)
		if index==12: await capture("joint")
		if index==9: await capture("succession")
		click("primary")
	print("PASS succession playable controls")
	quit()

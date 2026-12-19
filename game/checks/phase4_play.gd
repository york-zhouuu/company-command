extends "res://checks/bridges_play.gd"

func play() -> void:
	ui=load(ProjectSettings.get_setting("application/run/main_scene")).instantiate()
	ui.device_time=func():return wall
	root.add_child(ui)
	await process_frame
	for index in [0,1,2,3]:
		for j in ui.Drills.LABELS.size():
			if ui.game.config.get("drill",0)==index: break
			click("scenario")
		assert(ui.game.config.get("drill",0)==index)
		click("primary")
		await advance(5000000)
		click("north")
		await advance(Field.END)
		var v:Dictionary=ui.board.view
		assert(v.result.down.min()>0 and v.losses.all(func(l):return not l.by.is_empty()))
		click("timeline")
		assert(ui.board.page=="timeline" and not ui.board.view.timeline.is_empty())
		assert(index==0 or ui.board.view.timeline.any(func(e):return e.phase=="blocked"))
		print("drill ",index," result ",v.result)
		if index==1: await capture("passage")
		click("primary")
	print("PASS passage playable controls")
	quit()

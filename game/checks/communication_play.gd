extends "res://checks/bridges_play.gd"
## Send mouse input through the same controls used by the player.
var trials:=0

func play() -> void:
	ui=load(ProjectSettings.get_setting("application/run/main_scene")).instantiate()
	ui.device_time=func():return wall
	root.add_child(ui)
	await process_frame
	await capture("setup")
	for op in ["wait","ask","repeat","via"]:
		await relay(op)
	for mode in [0,1,2]:
		await compare(mode)
	for mode in [4,5,7,11]:
		await disclose(mode)
	for kind in ["B1","B4"]:
		var original=ui.parts.delivery_provider
		var view=ui.parts.knowledge_provider
		if kind=="B1": ui.parts.delivery_provider=preload("res://checks/fixtures/scan_delivery.gd")
		else: ui.parts.knowledge_provider=preload("res://checks/fixtures/replay_knowledge.gd")
		click("watch")
		click("watch")
		await relay("via")
		ui.parts.delivery_provider=original
		ui.parts.knowledge_provider=view
	if trials!=13:
		quit(1)
		return
	print("PASS real controls T01 T02 T06 T07 T09 T11 13 battles")
	quit()

func setup(mode:int) -> void:
	assert(ui.game.session.phase=="preparing")
	for i in ui.Channels.MODES.size():
		if ui.game.config.channel==mode: break
		click("channel")
	assert(ui.game.config.channel==mode)
	click("primary")

func conclude(label:String) -> void:
	await advance(Field.END)
	var v:Dictionary=ui.board.view
	assert(v.result.down.min()>0 and v.losses.all(func(l):return not l.by.is_empty()))
	print(label," first=",ui.game.orders.front().at," casualties=",v.result.down," held=",v.result.held)
	click("paths")
	assert(not ui.board.view.paths.is_empty())
	if label=="T01 via":
		ui.scrub.value=8600000
		await process_frame
		await capture("paths")
		assert(ui.board.orders_only)
		click("paths")
		assert(not ui.board.orders_only)
	click("radio")
	assert(not ui.board.view.has("result") and ui.board.view.shots.is_empty())
	click("people")
	assert(ui.board.view.has("people"))
	click("primary")
	await process_frame
	trials+=1

func relay(op:String) -> void:
	setup(3)
	await advance(5000000)
	click("north")
	await advance(6000000)
	assert(ui.recipient=="陈越")
	if op!="wait": click(op)
	if op=="via": await capture("via")
	await advance(8600000)
	if op=="via":
		await capture("returned")
		assert(ui.board.view.feedback["1/陈越"].any(func(r):return r.kind=="terminal"))
	elif op=="ask": assert(ui.board.view.feedback["1/陈越"].back().text=="未见该令")
	assert(ui.board.view.orders.size()==1)
	await conclude("T01 "+op)

func compare(mode:int) -> void:
	setup(mode)
	for at in range(100000,6000000,100000):
		await advance(at)
		if ui.board.view.reports.any(func(r):return r.tone=="enemy" and r.text.contains("北桥")):
			click("north")
			break
	assert(ui.game.orders.size()==1)
	await advance(8*Field.SECOND)
	if mode==0: await capture("report")
	await conclude("T02 "+str(mode))

func disclose(mode:int) -> void:
	setup(mode)
	await advance(5000000)
	click("north")
	if mode==7:
		click("follow")
		assert(ui.board.follow)
		await advance(6000000)
		assert(not ui.board.follow and not ui.board.view.markers["陈越"].has("p"))
		# Precise location was revoked. Independently authorised directions
		# may remain audible, but cannot carry the former position.
		assert(ui.effects.all(func(c):return c.get("sound")=="direction" and not c.has("p") and c.epoch==6000000))
		await capture("revoked")
	elif mode==11:
		var n:int=ui.board.view.unread.size()
		click("read")
		assert(ui.board.view.unread.size()==n-1)
	await advance(15*Field.SECOND)
	if mode==4:
		var u:Dictionary=ui.board.view.markers["许晴"]
		for down in [true,false]:
			var e:=InputEventMouseButton.new()
			e.button_index=MOUSE_BUTTON_LEFT
			e.pressed=down
			e.position=Vector2(28,148)+u.p*1.8
			root.push_input(e,true)
		assert(ui.board.selected=="许晴" and not u.health_current)
		await capture("stale")
	if mode==5:
		click("recipient")
		assert(ui.recipient=="贺宁" and ui.controls.follow.disabled)
		await capture("position")
	await conclude("T06/07/09 "+str(mode))

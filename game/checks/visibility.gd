extends SceneTree
const Assembly = preload("res://assembly.gd")
const Site = preload("res://station/site.gd")
const Motion = preload("res://station/motion.gd")
const Reports = preload("res://station/reports.gd")

func _initialize() -> void:
	var parts = Assembly.new()
	var normal = Reports.new("r")
	for reason in ["radio","hand","hesitation"]:
		var init := Site.initial()
		if reason == "radio":
			init.radio.send = false
		else:
			init.team.limits[reason] = "operate"
		var w = parts.world("r",init)
		var reports = Reports.new("r")
		for i in 6:
			w.advance("r", i*Site.SECOND)
			reports.check_in(w,true)
			reports.deliver(w)
		assert(reports.inbox(w.now).size()==1 and reports.inbox(w.now)[0].from=="二班")
		assert(reports.inbox(2*Site.SECOND).is_empty())
	for open in [false,true]:
		var initial := Site.initial()
		initial.door.open = open
		var w = parts.world("r",initial)
		var reports = Reports.new("r")
		for tick in range(1,77):
			w.advance("r",tick*Site.STEP)
			Motion.passage(w, ["walk"])
			assert(reports.route()==normal.route())
			reports.observe(w)
		assert(reports.route().blocked == not open)
		assert(reports.inbox(w.now).is_empty())
		assert(normal.route().blocked == false)
	print("PASS hidden obstruction / local observation / three reasons for silence")
	quit()

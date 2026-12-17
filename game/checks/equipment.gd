extends SceneTree
const Assembly = preload("res://assembly.gd")
const Equipment = preload("res://station/equipment.gd")
const Seats = preload("res://station/reservations.gd")

func _initialize() -> void:
	var parts = Assembly.new()
	var start := {"a":{"x":0,"y":0,"seat":"","limits":{},"task":"meet"},
		"b":{"x":0,"y":0,"seat":"","limits":{},"task":"stay"},
		"seat":{"x":2,"y":3,"occupant":""}, "truck":{"paint":"tan","power":true},
		"rack":{"unit":"old","vehicle":"truck"}, "kit":{"count":1},
		"old":{"mount":"rack","holder":"","send":false,"receive":true},
		"spare":{"mount":"","holder":"a","send":true,"receive":true}}
	for swapped in [false,true]:
		var w = parts.world("run",start)
		var plan = Equipment.plan_repair(w,"rack","kit")
		w.advance(w.run,1)
		w.commit(w.run,1,"painting","truck",{"truck":{"paint":"blue"}})
		if swapped:
			assert(Equipment.replace_radio(w,"rack","spare","b","swap") == "applied")
		var result = Equipment.repair(w,plan,"fix")
		assert(result == ("recheck" if swapped else "applied"))
		assert(w.read("kit",["count"]).count == (1 if swapped else 0))
		assert(w.read("old",["send"]).send == not swapped)
		assert(w.read("truck",["power"]).power and w.read("old",["receive"]).receive)
		if swapped:
			assert(w.read("old",["holder"]).holder == "b" and w.read("rack",["unit"]).unit == "spare")
			assert(w.read("spare",["mount","send"]) == {"mount":"rack","send":true})
		Equipment.restrict(w,"a","injury","operate",true,"wound")
		Equipment.restrict(w,"a","stress","operate",true,"shock")
		Equipment.restrict(w,"a","stress","operate",false,"rest")
		var local_copy = w.read("a", ["limits"])
		local_copy.limits.clear()
		assert(w.read("a", ["limits"]).limits == {"injury":"operate"})
		var seats = Seats.new("seat")
		var t = seats.reserve(w,"a")
		if swapped:
			var t2 = seats.transfer(w,t,"b")
			assert(not seats.release(w,t) and not seats.board(w,t))
			assert(seats.current() == t2 and seats.board(w,t2))
		else:
			assert(seats.board(w,t) and seats.transfer(w,t,"b").is_empty())
		assert(seats.reserve(w,"third").is_empty())
		assert(w.read("seat",["occupant"]).occupant == ("b" if swapped else "a"))
		assert(w.read("a",["task"]).task == "meet")
		assert(seats.current().is_empty())
	print("PASS radio replacement, repair dependencies, limits, seat transfer in both orders")
	quit()

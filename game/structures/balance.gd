extends RefCounted
## Shared between commissioning and the live structure. A member is split
## into an entry and an exit so all of its joints share the same section.
const SOURCE := "@weight"
const GROUND := "@ground"

static func _edge(graph: Dictionary, a: String, b: String, capacity: int, name: String) -> void:
	var forward: Array = graph.get_or_add(a, [])
	var reverse: Array = graph.get_or_add(b, [])
	var link = {"to":b, "back":reverse.size(), "left":capacity, "initial":capacity,"name":name}
	reverse.append({"to":a,"back":forward.size(),"left":0,"initial":0,"name":""})
	forward.append(link)

static func _augment(graph: Dictionary) -> Dictionary:
	var found = {}
	var todo = [SOURCE]
	var i = 0
	while i < todo.size():
		var here = todo[i]
		i += 1
		for arc in graph[here]:
			if arc.left <= 0 or arc.to == SOURCE or found.has(arc.to):
				continue
			found[arc.to] = {"node":here,"arc":arc}
			if arc.to == GROUND:
				return found
			todo.append(arc.to)
	return found

static func factor(material: Dictionary, portion: float) -> float:
	portion = clampf(portion,0,1)
	var last = [0.0,0.0]
	for sample in material.get("curve", []):
		if sample[0] > last[0] and portion <= sample[0]:
			return lerpf(last[1], sample[1], inverse_lerp(last[0],sample[0],portion))
		last = sample
	return portion

static func solve(nodes: Dictionary, joints: Array, loads: Dictionary, step: float) -> Dictionary:
	var graph = {SOURCE:[], GROUND:[]}
	var mass = {}
	var grounded = {}
	var inverse = {}
	var names = nodes.keys()
	names.sort()
	for id in names:
		var n: Dictionary = nodes[id]
		mass[id] = n.mass
		if n.anchor and n.limit > 0:
			grounded[id] = true
	for item in loads.values():
		var sum = 0.0
		for id in item.shares:
			if not nodes.has(id) or item.shares[id] < 0:
				return {"error":"unbound_load/" + str(id)}
			sum += item.shares[id]
			mass[id] += item.mass * item.shares[id]
		if not is_equal_approx(sum,1.0):
			return {"error":"load_shares"}
	for id in names:
		var n: Dictionary = nodes[id]
		_edge(graph,SOURCE,id,ceili(mass[id]/step),"")
		_edge(graph,id,id+"!",floori(n.limit/step),id)
		if n.anchor:
			_edge(graph,id+"!",GROUND,floori(n.limit/step),"ground/"+id)
	for joint in joints:
		if not nodes.has(joint.a) or not nodes.has(joint.b) or joint.limit < step:
			continue
		_edge(graph,joint.a+"!",joint.b,floori(joint.limit/step),joint.id)
		inverse.get_or_add(joint.b,[]).append(joint.a)
	var pending = grounded.keys()
	while not pending.is_empty():
		var key = pending.pop_back()
		for child in inverse.get(key,[]):
			if not grounded.has(child) and nodes[child].limit >= step:
				grounded[child] = true
				pending.append(child)
	var path = _augment(graph)
	while path.has(GROUND):
		var node = GROUND
		var flow: int = path[node].arc.left
		while node != SOURCE:
			flow = mini(flow,path[node].arc.left)
			node = path[node].node
		node = GROUND
		while node != SOURCE:
			var arc: Dictionary = path[node].arc
			arc.left -= flow
			graph[node][arc.back].left += flow
			node = path[node].node
		path = _augment(graph)
	var isolated = []
	var excess = {}
	var allocation = {}
	var residual = {}
	for id in names:
		if not grounded.has(id):
			isolated.append(id)
	for source_id in graph:
		for arc in graph[source_id]:
			if arc.name != "":
				allocation[arc.name] = (arc.initial - arc.left)*step
				residual[arc.name] = arc.left*step
	# Each unmet root distributes its deficit across the saturated cut it
	# can actually reach. Unrelated foundations cannot receive this load.
	for root in graph[SOURCE]:
		if root.left == 0 or not grounded.has(root.to):
			continue
		var seen = {}
		var visit = [root.to]
		var cut = {}
		var total = 0.0
		while not visit.is_empty():
			var v = visit.pop_back()
			if seen.has(v):
				continue
			seen[v] = true
			for arc in graph[v]:
				if arc.to == SOURCE:
					continue
				if arc.left > 0:
					visit.append(arc.to)
				elif arc.name != "" and not path.has(arc.to):
					var member = v.trim_suffix("!")
					var stiffness: float = nodes[member].stiffness
					cut[member] = cut.get(member,0.0) + stiffness
					total += stiffness
		if total == 0.0:
			return {"error":"unresolved_cut"}
		for member in cut:
			excess[member] = excess.get(member,0.0) + root.left*step*cut[member]/total
	return {"stable": isolated.is_empty() and excess.is_empty(), "isolated":isolated,
		"excess":excess, "allocation":allocation, "remaining":residual}

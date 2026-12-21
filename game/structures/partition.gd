extends RefCounted
## Mixed-radix traversal of permitted plan, room and opening choices.
## The search cursor only stores the current assignment.
var fields = []
var indices = []

func configure(template: Dictionary, seed_key: String, mode: String) -> String:
	for i in template.get("levels",[]).size():
		var l: Dictionary = template.levels[i]
		for z in l.get("rooms",[]).size():
			for x in l.rooms[z].size():
				var options = l.rooms[z][x]
				if options is Array:
					_add([i,z,x],options,seed_key)
	for edge in template.get("openings",{}):
		if template.openings[edge] is Array:
			_add([edge],template.openings[edge],seed_key)
	for entry in fields:
		if entry.options.is_empty() or (mode=="fixed" and entry.options.size()!=1):
			return "invalid_layout_domain"
	fields.sort_custom(func(a,b):
		if a.options.size()==b.options.size():
			return str(a.where)<str(b.where)
		return a.options.size()<b.options.size())
	return ""

func _add(path: Array, options: Array, seed_key: String) -> void:
	var ordered = options.duplicate(true)
	var prefix = seed_key+JSON.stringify(path)
	ordered.sort_custom(func(a,b): return (prefix+str(a)).sha256_text()<(prefix+str(b)).sha256_text())
	fields.append({"where":path,"options":ordered})
	indices.append(0)

func advance() -> bool:
	for i in range(fields.size()-1,-1,-1):
		indices[i] += 1
		if indices[i] < fields[i].options.size():
			return true
		indices[i] = 0
	return false

func assign(template: Dictionary) -> Dictionary:
	var candidate = template.duplicate(true)
	for i in fields.size():
		var field = fields[i]
		var path = field.where
		var value = field.options[indices[i]]
		if path.size()==1:
			if value==null:
				candidate.openings.erase(path[0])
			else:
				candidate.openings[path[0]]=value
		else:
			candidate.levels[path[0]].rooms[path[1]][path[2]]=value
	return candidate

static func rooms_valid(level: Dictionary, plan: Dictionary) -> bool:
	var grid = level.rooms
	var occupancy = {}
	var area = {}
	var links = {}
	for z in grid.size():
		for x in grid[z].size():
			var name = grid[z][x]
			if not name is String:
				return false
			if name == "":
				continue
			occupancy.get_or_add(name,[]).append(Vector3i(x,0,z))
			area[name] = area.get(name,0.0)+plan.x[x]*plan.z[z]
			for n in [Vector3i(x+1,0,z),Vector3i(x,0,z+1)]:
				if n.z<grid.size() and n.x<grid[n.z].size():
					var neighbor = grid[n.z][n.x]
					links.get_or_add(name,[]).append(neighbor)
					links.get_or_add(neighbor,[]).append(name)
	if occupancy.is_empty():
		return false
	for name in level.get("requirements",{}):
		var limit = level.requirements[name]
		if not area.has(name) or area[name] < limit.get("min_area",0) or area[name] > limit.get("max_area",INF):
			return false
		for other in limit.get("adjacent",[]):
			if not other in links.get(name,[]):
				return false
	for cells in occupancy.values():
		var todo = [cells.pop_back()]
		while not todo.is_empty():
			var at = todo.pop_back()
			for dir in [Vector3i.RIGHT,Vector3i.LEFT,Vector3i.BACK,Vector3i.FORWARD]:
				if cells.has(at+dir):
					cells.erase(at+dir)
					todo.append(at+dir)
		if not cells.is_empty():
			return false
	return true

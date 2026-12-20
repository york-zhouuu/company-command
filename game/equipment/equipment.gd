extends "../runtime/work.gd"
var material
## E5 owns the meaning of a device. A definition is immutable for this session.
var _models := {}

static func declaration() -> Dictionary:
	return {"version": 2, "fields": {
		"model": {"type": TYPE_STRING, "writers": []},
		"functions": {"type": TYPE_DICTIONARY, "indexed": true},
		"stock": {"type": TYPE_INT, "minimum": 0},
		"owner": {"type": TYPE_STRING},
		"inscriptions": {"type": TYPE_DICTIONARY, "indexed":true},
		"service": {"type": TYPE_DICTIONARY}},
		"relations": {"mounted": {"writer": "E5", "fits": _mount, "capacity": _one},
			"carried": {"writer": "E5", "fits": _carried}}}

static func _mount(item: Dictionary, slot: Dictionary) -> bool:
	return item.has("model") and slot.get("socket", []).has(item.model)

static func _one(_slot: Dictionary) -> int:
	return 1

static func _carried(item: Dictionary, carrier: Dictionary) -> bool:
	return item.has("model") and carrier.has("identity")

func configure(models: Dictionary, definitions: Dictionary) -> String:
	for id in definitions:
		var row: Dictionary = definitions[id]
		var model: Dictionary = models.get(row.get("model", ""), {})
		if not model.has("functions") or not row.has("functions"):
			return "unknown_model"
		if model.has("protection"):
			var layer: Dictionary = model.protection
			if not layer.get("zones") is Array or not layer.get("order") is int or not model.functions.has(layer.get("function")) or layer.get("capacity",0)<=0 or layer.get("fraction",0)<=0 or layer.fraction>1:
				return "invalid_protection"
		for name in model.functions:
			if not row.functions.get(name) is bool:
				return "missing_function"
			var operation: Dictionary = model.functions[name]
			if operation.get("cost", 0) < 0 or operation.get("duration", 0) < 0:
				return "invalid_operation"
		for recipe in model.get("maintenance", {}).values():
			for step in recipe:
				if step.duration <= 0 or step.get("count", 0) < 0:
					return "invalid_step"
	_models = models.duplicate(true)
	return ""

func medical():
	return preload("medical_use.gd").new(facts,_models)

func damage(id: String, item: String, function: String, source: int, at: int, effect: Array = []) -> Dictionary:
	return submit(id, at, {"op": "damage", "item": item, "function": function, "cause": source, "effect": effect})

func attach(id: String, item: String, destination: Dictionary, at: int, replaced := "", displaced_to := {}) -> Dictionary:
	return submit(id, at, {"op": "attach", "item": item, "destination": destination,
		"replaced": replaced, "displaced_to": displaced_to})

func hand_over(id: String, item: String, owner: String, destination: Dictionary, at: int) -> Dictionary:
	return submit(id, at, {"op": "handover", "item": item, "destination": destination, "owner": owner})

func maintenance(id: String, item: String, actor: String, function: String, material: String) -> Dictionary:
	var row: Dictionary = facts.read(item, ["model", "service"]).get("facts", {})
	var progress: Dictionary = row.get("service", {})
	var step: int = progress.get(function, 0)
	var recipe: Array = _models.get(row.get("model", ""), {}).get("maintenance", {}).get(function, [])
	if step >= recipe.size():
		return {"status": "missing_recipe"}
	return submit(id, facts.cursor().at + recipe[step].duration, {"op": "repair", "item": item, "actor": actor,
		"function": function, "material": material, "stage": step})

func _repair(draft, task: Dictionary, row: Dictionary) -> String:
	var recipe: Array = _models[row.model].maintenance[task.function]
	var step: Dictionary = recipe[task.stage]
	var actor: Dictionary = draft.read(task.actor, ["skills", "body_limits", "stress_limits"])
	if not actor.get("skills", []).has(step.skill):
		return "missing_skill"
	for field in ["body_limits", "stress_limits"]:
		for limit in actor.get(field, {}).values():
			if limit.get("blocks", []).has("service"):
				return "unable_to_repair"
	if row.placement.get("host") != task.actor:
		return "not_held"
	var count: int = step.get("count", 0)
	if count > 0:
		var part: Dictionary = draft.read(task.material, ["stock", "model", "placement"])
		if part.get("model") != step.material or part.placement.get("host") != task.actor or part.stock < count:
			return "missing_material"
		draft.set_fact(task.material, "stock", part.stock - count)
	var progress: Dictionary = row.get("service", {})
	if task.stage + 1 == recipe.size():
		progress.erase(task.function)
		draft.set_entry(task.item, "functions", task.function, true)
	else:
		progress[task.function] = task.stage + 1
	draft.set_fact(task.item, "service", progress)
	return ""

func prepare(job: Dictionary, _at: int) -> Dictionary:
	var task: Dictionary = job.data
	var draft = facts.begin(job.id, task.item, task.op, basis(job), task.get("function", ""))
	if task.op == "damage":
		if draft.read_entry(task.item, "functions", task.function) == null:
			return reject("missing_function")
		draft.consequence(task.cause, task.effect)
		var operation_profile := operation(task.item, task.function)
		draft.emit_here(operation_profile.get("damage_stimuli", {}), _at)
		draft.set_entry(task.item, "functions", task.function, false)
	elif task.op == "repair":
		var row: Dictionary = draft.read(task.item, ["model", "placement", "service"])
		if not row.has("model") or draft.read_entry(task.item, "functions", task.function) != false:
			return reject("not_damaged")
		var issue := _repair(draft, task, row)
		if not issue.is_empty():
			return reject(issue)
	else:
		var device: Dictionary = draft.read(task.item, ["model", "placement", "geometry"])
		if not device.has("model"):
			return reject("missing_device")
		if task.destination.has("host"):
			draft.read(task.destination.host, ["members", "socket", "identity"])
		if task.op == "handover":
			if not draft.read(task.owner, ["identity"]).has("identity"):
				return reject("missing_owner")
			draft.set_fact(task.item, "owner", task.owner)
		elif not task.replaced.is_empty():
			var old: Dictionary = draft.read(task.replaced, ["placement", "model"])
			if old.get("placement", {}).get("host") != task.destination.get("host"):
				return reject("wrong_component")
			draft.set_fact(task.replaced, "placement", task.displaced_to)
		draft.set_fact(task.item, "placement", task.destination)
		if device.get("geometry", {}).get("physical", false):
			draft.spatial = {"item": task.item, "from": device.placement, "target": task.destination}
	return {"group": draft}

func operation(item: String, function: String) -> Dictionary:
	var row: Dictionary = facts.read(item, ["model"]).get("facts", {})
	return _models.get(row.get("model", ""), {}).get("functions", {}).get(function, {}).duplicate(true)

func complete(job: Dictionary, point: Dictionary, at: int):
	return perform(job,point,at,"B1")

func perform(job: Dictionary, point: Dictionary, at: int, partner: String):
	if partner not in ["B1","E3"]:
		return null
	var task: Dictionary = job.data
	var contribution = facts.begin(job.id, task.item, "operate", point, task.function)
	var row: Dictionary = contribution.read(task.item, ["model", "placement"])
	var act: Dictionary = _models.get(row.get("model", ""), {}).get("functions", {}).get(task.function, {})
	if contribution.read_entry(task.item, "functions", task.function) != true or not act.has("duration"):
		return null
	if point.at + act.duration > at or row.placement.get("host") != task.host:
		return null
	var current = facts.begin(job.id, task.item, "consumption", facts.cursor(), task.function)
	var stock: Dictionary = current.read(task.item, ["stock"])
	var cost: int = act.get("cost", 0)
	if stock.get("stock", 0) < cost:
		return null
	if cost > 0:
		current.set_fact(task.item, "stock", stock.stock - cost)
	if act.has("stimuli"):
		current.emit_here(act.stimuli, at)
	contribution.require(partner)
	current.require(partner)
	return [contribution, current]

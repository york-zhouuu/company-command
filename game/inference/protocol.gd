extends RefCounted
## The application owns the authorized field names. Only model-visible text is serialized.
const Data = preload("../world/contract.gd")
const COMMON := ["actor","term","post","purpose","work","generation","turn","package","version","deadline","task","progress"]
const CHOICE := ["question","options","state"]
const PLAN := ["orders","reports","tools"]
const OPTIONAL := ["interruption","resume"]

static func _text(value) -> bool:
	return value is String and not value.strip_edges().is_empty()

static func _version(value) -> bool:
	return value is int and value >= 0 or _text(value)

static func _fields(value, required: Array, optional := []) -> bool:
	if not value is Dictionary or not value.has_all(required): return false
	for k in value:
		if k not in required and k not in optional: return false
	return true

static func _visible(value, depth := 0) -> bool:
	if depth > 24: return false
	if value is Dictionary:
		for k in value:
			if not _text(k) or not _visible(value[k],depth+1): return false
	elif value is Array:
		for part in value:
			if not _visible(part,depth+1): return false
	elif typeof(value) not in [TYPE_BOOL,TYPE_INT,TYPE_FLOAT,TYPE_STRING]: return false
	return true

static func validate(q: Dictionary, kind: String, profile: Dictionary) -> String:
	var choose := kind == "choose"
	if not _fields(q,COMMON + (CHOICE if choose else PLAN),OPTIONAL if choose else ["parent","feedback"]):
		return "invalid_fields"
	if not _visible(q) or not Data.plain(q): return "invalid_value"
	for k in ["actor","purpose","work","package","task"]:
		if not _text(q[k]): return "missing_" + k
	if not q.post is String or not choose and not _text(q.post): return "invalid_post"
	if q.progress in ["",{},[]] or not q.version is int or q.version < 0: return "missing_context"
	for k in ["term","generation","turn"]:
		if not q[k] is int or q[k] < 0: return "invalid_" + k
	if not q.deadline is Dictionary: return "invalid_deadline"
	if not q.deadline.is_empty():
		if not _fields(q.deadline,["at","inclusive"]) or not q.deadline.at is int or q.deadline.at < 0 or not q.deadline.inclusive is bool:
			return "invalid_deadline"
	var seen := {}
	if choose:
		if q.turn != 0 or not _text(q.question) or q.state in ["",{},[]]: return "invalid_choice"
		if not q.options is Array or q.options.size() < 2 or q.options.size() > int(profile.candidates): return "option_count"
		for option in q.options:
			if not _fields(option,["id","method","target","version","text"]) or not _text(option.id) or not _text(option.method) or not _text(option.target) or not _version(option.version) or not _text(option.text):
				return "invalid_option"
			if seen.has(option.id): return "duplicate_option"
			seen[option.id] = true
	else:
		if not q.tools is Array or not q.reports is Array or q.orders in ["",{},[]]: return "invalid_brief"
		if q.turn == 0 and (q.has("parent") or q.has("feedback")): return "unexpected_parent"
		if q.turn > 0:
			if not _text(q.get("parent")) or not _fields(q.get("feedback"),["source","receipt","at","tool","package","version","result"]): return "missing_feedback"
			var feedback: Dictionary = q.feedback
			if not _text(feedback.source) or not _text(feedback.receipt) or not feedback.at is int or feedback.at < 0:
				return "invalid_feedback"
			if not feedback.package is String or not feedback.version is int: return "wrong_feedback"
			if not feedback.tool is Dictionary or feedback.package != q.package or feedback.version != q.version or feedback.result in ["",{},[]]:
				return "wrong_feedback"
		for tool in q.tools:
			if not _fields(tool,["name","version","arguments"]) or not _text(tool.name) or not _version(tool.version) or not tool.arguments is Dictionary:
				return "invalid_tool"
			if seen.has(tool.name): return "duplicate_tool"
			seen[tool.name] = true
			for name in tool.arguments:
				var values = tool.arguments[name]
				if not values is Array or values.is_empty(): return "missing_argument_range"
				for value in values:
					if typeof(value) not in [TYPE_INT,TYPE_FLOAT,TYPE_BOOL,TYPE_STRING]: return "invalid_argument_range"
	return ""

static func payload(q: Dictionary, view: Dictionary) -> Dictionary:
	# The packet's dependency graph, expiry and issuer stay in the game.
	var facts := {"task":q.task,"progress":q.progress,"personal":view.text,"items":view.items}
	for k in OPTIONAL + ["state","orders","reports","tools"]:
		if q.has(k): facts[k] = q[k]
	if q.has("feedback"):
		facts.feedback = {"tool":q.feedback.tool,"source":q.feedback.source,"at":q.feedback.at,"result":q.feedback.result}
	var result := {"context":facts}
	if q.has("options"):
		result.question = q.question
		result.options = []
		for option in q.options: result.options.append(option.text)
	return result

static func _parse_scores(raw, q: Dictionary) -> Dictionary:
	if not raw is Array or raw.size() != q.options.size(): return {"status":"missing_score"}
	var scores := []
	var best := -INF
	var winner := ""
	var tied := false
	for i in raw.size():
		var item = raw[i]
		if not _fields(item,["slot","score"]) or item.slot != i or typeof(item.score) not in [TYPE_FLOAT,TYPE_INT] or not is_finite(item.score):
			return {"status":"invalid_score"}
		var id: String = q.options[i].id
		scores.append({"id":id,"value":item.score})
		if item.score == best: tied = true
		elif item.score > best:
			winner = id
			best = item.score
			tied = false
	return {"status":"tie" if tied else "ok","choice":"" if tied else winner,"scores":scores,"scale":"logit","direction":"max"}

static func _matches(typed, value) -> bool:
	if not typed is Array or typed.size() != 2 or not typed[0] is String: return false
	match typeof(value):
		TYPE_INT: return typed[0] == "int" and typed[1] is String and typed[1] == str(value)
		TYPE_FLOAT: return typed[0] == "float" and typed[1] is float and typed[1] == value
		TYPE_STRING: return typed[0] == "string" and typed[1] is String and typed[1] == value
		TYPE_BOOL: return typed[0] == "bool" and typed[1] is bool and typed[1] == value
	return false

static func _parse_plan(result, q: Dictionary) -> Dictionary:
	if not result is Dictionary or not result.get("kind") is String: return {"status":"invalid_output"}
	match result.kind:
		"draft":
			if not _fields(result,["kind","text"]) or not _text(result.text): return {"status":"invalid_draft"}
		"wait":
			if not _fields(result,["kind"]): return {"status":"invalid_wait"}
		"tool":
			if not _fields(result,["kind","name","version","arguments"]) or not result.arguments is Dictionary or not _text(result.name):
				return {"status":"invalid_tool"}
			for tool in q.tools:
				if result.name != tool.name or not _matches(result.version,tool.version): continue
				if not _fields(result.arguments,tool.arguments.keys()): return {"status":"invalid_arguments"}
				var args := {}
				for k in result.arguments:
					for allowed in tool.arguments[k]:
						if _matches(result.arguments[k],allowed):
							args[k] = allowed
							break
					if not args.has(k): return {"status":"invalid_arguments"}
				return {"status":"ok","intent":{"kind":"tool","name":tool.name,"version":tool.version,"arguments":args}}
			return {"status":"unapproved_tool"}
		_: return {"status":"invalid_output"}
	return {"status":"ok","intent":result}

static func parse(kind: String, event: Dictionary, q: Dictionary) -> Dictionary:
	if kind == "choose": return _parse_scores(event.get("raw"),q)
	if not _text(event.get("raw")): return {"status":"invalid_output"}
	return _parse_plan(event.get("parsed"),q)

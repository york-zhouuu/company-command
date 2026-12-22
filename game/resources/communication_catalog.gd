extends RefCounted
var sentence_marks := "。！？!?\n"

func sentences(parts: Array) -> Array:
	var output := []
	var phrase := ""
	for part in parts:
		if not part is String: return []
		for character in part:
			phrase += character
			if character in sentence_marks:
				if phrase.strip_edges()!="": output.append(phrase)
				phrase = ""
	if phrase.strip_edges()!="": output.append(phrase)
	return output

## G6. Channel names and numeric operating conditions belong to the content revision.
const MODES := ["text", "voice", "shout", "courier"]
const FUNCTIONS := ["send", "receive", "display", "alert", "record", "play", "store", "transcribe", "summarize", "relay", "sample"]
var channels := {}
var revision := ""

func freeze(source: Dictionary) -> String:
	if source.is_empty():
		return ""
	if source.get("version") != 1 or not source.get("revision") is String or source.revision.is_empty() or not source.get("channels") is Dictionary:
		return "communication_version"
	for key in source.channels:
		var row = source.channels[key]
		if not key is String or key.is_empty() or not row is Dictionary or not row.get("mode") in MODES:
			return "invalid_medium"
		if not preload("action_methods.gd").valid_sharing(row): return "channel_sharing/"+key
		for field in ["capacity", "duration", "ttl", "retain", "retry"]:
			if not row.get(field) is int or row[field] <= 0:
				return "invalid_channel/" + field
		for field in ["delay", "retries", "storage", "priority"]:
			if not row.get(field, 0) is int or row.get(field, 0) < 0:
				return "invalid_channel/" + field
		for field in ["range", "interference", "reach"]:
			if row.has(field) and (not (row[field] is float or row[field] is int) or row[field] < 0):
				return "invalid_channel/" + field
		for field in ["routes", "receipts", "environment", "alternatives", "fields", "processing"]:
			if not row.get(field, []) is Array:
				return "invalid_list/" + field
		if row.has("routes") and row.routes.is_empty():
			return "missing_route"
		if row.mode == "courier" and row.get("range",0) <= 0:
			return "missing_handover_range"
		if row.mode == "text" and (not row.get("functions",{}).has("store") or not row.functions.has("display")):
			return "missing_text_access"
		if row.mode == "voice" and row.get("functions",{}).has("record") and not row.functions.has("store"):
			return "missing_record_storage"
		for path in row.get("routes", []):
			if not path is Array:
				return "invalid_route"
			var seen := {}
			for hop in path:
				if not hop is String or seen.has(hop):
					return "relay_loop"
				seen[hop] = true
		if not row.get("functions",{}) is Dictionary or not row.get("effects",{}) is Dictionary:
			return "invalid_medium_operations"
		if row.mode in ["voice","text"] and row.get("effects",{}).has("alert") and not row.get("functions",{}).has("alert"):
			return "missing_alert_function"
		for op in row.get("functions", {}):
			if op not in FUNCTIONS or not row.functions[op] is String or row.functions[op].is_empty():
				return "invalid_function"
		for op in row.get("processing", []):
			if op not in ["transcribe", "summarize"] or not row.get("functions", {}).has(op):
				return "invalid_processing"
		for event in row.get("receipts", []):
			if event not in ["received", "opened", "played", "button"]:
				return "invalid_receipt"
		if row.mode in ["text","voice"] and (not row.get("functions", {}).has("send") or not row.functions.has("receive")):
			return "missing_device_operation"
		for op in row.get("effects", {}):
			var profile = row.effects[op]
			if not profile is Dictionary or not profile.get("kind") in ["sound","light","vibration"] or profile.get("radius", -1) < 0 or profile.get("intensity", 0) <= 0:
				return "invalid_effect"
		if row.mode in ["shout","voice"] and row.get("effects", {}).get("speech", {}).get("kind") != "sound":
			return "missing_voice"
		if row.mode in ["text","courier"] and row.get("effects", {}).get("display", {}).get("kind") != "light":
			return "missing_display"
		channels[key] = row.duplicate(true)
	for rule in channels.values():
		for other in rule.get("alternatives", []):
			if not channels.has(other) or channels[other].mode != rule.mode:
				return "incompatible_path"
		if not channels.has(rule.get("reverse", channels.find_key(rule))):
			return "unknown_return_channel"
	revision = source.revision
	return ""

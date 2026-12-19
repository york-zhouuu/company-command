extends RefCounted
# Vocabulary and recall error used only by the old station exercise.
static func describe(mode: String, entry: Dictionary, other: Dictionary) -> Dictionary:
	if mode=="confused" and not other.is_empty() and entry.value.contains("停用"):
		return {"value":"好像是%s停用，方向没把握"%other.value,"extra":[other.id]}
	if mode=="vague" and entry.value.contains("停用"):
		return {"value":"有一处停用，地点没把握"}
	return {}

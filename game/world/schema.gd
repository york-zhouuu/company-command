extends RefCounted
## Shared vocabulary only. Each source declares its fields and operations.
const LOCAL = ["kind","present","placement","members"]
const SPACE = LOCAL + ["geometry","pose"]
const LIMITS = ["body_limits","stress_limits"]
const SIGNALS = ["sound","light","vibration","body"]
const PLACE = ["placement","geometry"]
const PHYSICAL = PLACE + ["mass","mobility"]
const RESOURCE = PHYSICAL + ["capacity","socket","support","passage"]

static func source(fields: Array, required: Array, dynamic := false) -> Dictionary:
	return {"fields":fields,"required":required,"dynamic":dynamic}

static func positioned(child: Dictionary, parent: Dictionary) -> bool:
	return child.has("placement") and parent.has("placement")

static func grant(definition: Dictionary, rights: Dictionary) -> Dictionary:
	if rights.has("emit"): rights.personal_signals = ["body"]
	return {"definition":definition,"rights":rights}

extends RefCounted
## G6 owns time, retention, salience, competition and expression settings.
const FACETS := ["text","place","time","subject","method","negative","condition","source","space"]
var revision := ""
var profiles := {}
var lexical := {}

func freeze(data: Dictionary) -> String:
	if data.is_empty():
		return ""
	if data.get("version") != 1 or not data.get("revision") is String or data.revision.is_empty() or not data.get("profiles") is Dictionary:
		return "memory_revision"
	for key in data.profiles:
		var p = data.profiles[key]
		if not p is Dictionary or not p.get("retention") is Dictionary:
			return "memory_profile"
		for field in ["reserve","slots","recover","protect","recall","rehearse","focus","organize","budget","lifetime","fresh","interference","boost","page"]:
			if not p.get(field) is int or p[field] < 1:
				return "memory_profile/"+field
		for facet in FACETS:
			if not p.retention.get(facet) is int or p.retention[facet] < p.protect:
				return "retention/"+facet
		if not p.get("labels",{}) is Dictionary:
			return "memory_labels"
	for word in data.get("lexicon",{}):
		var entry = data.lexicon[word]
		if not word is String or word == "" or not entry is Dictionary or entry.get("facet") not in FACETS:
			return "invalid_memory_term"
	profiles = data.profiles.duplicate(true)
	revision = data.revision
	lexical = data.get("lexicon",{}).duplicate(true)
	return ""

func facets(text: String) -> Dictionary:
	var tags := {}
	for word in lexical:
		if text.contains(word):
			var entry: Dictionary = lexical[word]
			tags.get_or_add(entry.facet,[]).append(word)
	return tags

extends RefCounted
## C2 attendance keys identify one deployment, never a transferable position.
var _references := {}

func configure(source: Dictionary) -> String:
	var refs = source.get("sensory", {})
	if not refs is Dictionary:
		return "attendance"
	for identity in refs:
		if not identity is String or not refs[identity] is String or refs[identity].is_empty():
			return "profile_reference"
	_references = refs.duplicate()
	return ""

func profile_for(person: Dictionary) -> String:
	if person.get("kind") != "person" or not person.get("present", false):
		return ""
	return _references.get(person.identity, "")

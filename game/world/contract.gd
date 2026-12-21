extends RefCounted
## Frozen ownership and projection contract. Content can reference these names,
## never install implementations or widen a grant.
var fields := {}
var edges := {}
var founders := {}
var readers := {}
var routes := {}
var versions := {}
var _sealed := false

static func plain(v) -> bool:
	match typeof(v):
		TYPE_NIL, TYPE_BOOL, TYPE_INT, TYPE_STRING, TYPE_VECTOR3I:
			return true
		TYPE_FLOAT:
			return is_finite(v)
		TYPE_VECTOR3, TYPE_BASIS, TYPE_TRANSFORM3D, TYPE_QUATERNION, TYPE_AABB:
			return v.is_finite()
		TYPE_ARRAY:
			for element in v:
				if not plain(element):
					return false
		TYPE_DICTIONARY:
			for k in v:
				if not (k is String or k is int) or not plain(v[k]):
					return false
		_:
			return false
	return true

static func copy(v):
	return v.duplicate(true) if v is Array or v is Dictionary else v

func declare(owner: String, declaration: Dictionary, approved: Dictionary) -> String:
	if _sealed or versions.has(owner) or not approved.has(owner):
		return "invalid_authority"
	var rights: Dictionary = approved[owner]
	var version: int = declaration.get("version", 0)
	if version <= 0:
		return "missing_version"
	for name in declaration.get("fields", {}):
		if fields.has(name) or name in ["kind", "present", "origin", "members"]:
			return "duplicate_field/" + name
		var rule: Dictionary = declaration.fields[name].duplicate(true)
		for writer in rule.get("writers", [owner]):
			if not approved.has(writer) or not approved[writer].get("write", []).has(name):
				return "unauthorized_field/" + name
		rule.owner = owner
		rule.writers = rule.get("writers", [owner])
		fields[name] = rule
	for relation in declaration.get("relations", {}):
		if edges.has(relation) or not rights.get("relations", []).has(relation):
			return "invalid_relation/" + relation
		edges[relation] = declaration.relations[relation].duplicate(true)
	versions[owner] = version
	return ""

func freeze(approved: Dictionary) -> String:
	if _sealed:
		return "sealed"
	for owner in approved:
		var grant: Dictionary = approved[owner]
		if grant.has("creation"):
			founders[owner] = grant.creation
		for name in grant.get("read", []):
			if not fields.has(name) and not name in ["kind", "present", "origin", "members"]:
				return "missing_field/" + name
		readers[owner] = grant.get("read", []).duplicate()
		routes[owner] = grant.get("deliver", []).duplicate()
	for relation in edges.values():
		if not versions.has(relation.writer):
			return "missing_relation_owner"
	_sealed = true
	return ""

func accepts(field: String, value, kind: String) -> bool:
	if not fields.has(field):
		return false
	var rule: Dictionary = fields[field]
	if rule.has("kinds") and not rule.kinds.has(kind):
		return false
	if typeof(value) != rule.type:
		return false
	if rule.has("minimum") and value < rule.minimum:
		return false
	if rule.has("accept"):
		return rule.accept.call(value)
	return true

func projected(purpose: String, data: Dictionary) -> Dictionary:
	var out := {}
	for field in readers[purpose]:
		if data.has(field):
			var filter = fields.get(field, {}).get("project", {}).get(purpose)
			out[field] = copy(filter.call(data[field]) if filter != null else data[field])
	return out

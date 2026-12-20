extends RefCounted
## C5 projects the conscious aspect of effective responses. Never return
## a physical cause, hidden score, or the stress ledger to the recipient.
const Vault = preload("../runtime/vault.gd")
var active := {}

var _reader: Callable

func _init(source: Callable) -> void:
	_reader = source

func delivery(actor: String, now: int) -> Dictionary:
	var items := collect(actor,_reader.call(actor),now)
	return {"items":items,"due":deadline(now)}

func capture() -> Dictionary:
	return active.duplicate(true)

func restore(state: Dictionary) -> void:
	active = state.duplicate(true)

func collect(actor: String, reader, now: int) -> Array:
	var entries: Dictionary = reader.read(actor,["stress_limits"]).get("facts",{}).get("stress_limits",{})
	var before: Dictionary = active.get_or_add(actor,{})
	var out := []
	for key in entries:
		var felt = entries[key].get("felt")
		if not felt is Dictionary or not felt.get("text") is String or felt.text.is_empty() or felt.get("until",now+1) <= now:
			continue
		var item := {"text":felt.text,"until":felt.get("until",9223372036854775807),"link":felt.get("link","")}
		if before.has(key) and before[key].value == item:
			continue
		var id: String = before.get(key,{}).get("id",Vault.identity())
		before[key] = {"value":item,"id":id}
		out.append({"id":id,"at":now,"change":"eased" if felt.get("eased",false) else "felt","value":item})
	for key in before.keys():
		if not entries.has(key) or not entries[key].get("felt") is Dictionary or entries[key].felt.get("until",now+1) <= now:
			out.append({"id":before[key].id,"at":now,"change":"ended","value":{"text":"","link":before[key].value.link}})
			before.erase(key)
	return out

func deadline(now: int) -> int:
	var due := -1
	for table in active.values():
		for row in table.values():
			if row.value.until > now and (due < 0 or row.value.until < due):
				due = row.value.until
	return due

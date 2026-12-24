extends RefCounted
## X2. A v2 boolean cannot tell a depleted battery from a broken transmitter.
## Migrate only if neither the manifests nor E2 contain an old item or transfer.
static func migrate(saved: Dictionary, storage) -> Dictionary:
	var owners: Dictionary = saved.get("owners",{})
	var content: Dictionary = saved.get("content",{})
	if not content.get("entities",{}).get("E5",{}).is_empty() or not owners.get("E5",{}).is_empty():
		return {}
	var shared: Dictionary = owners.get("B1",{}).get("sharing",{})
	for supplied in shared.get("supplied",{}).values():
		for field in supplied:
			if field!="progress":
				return {}
	if not owners.get("H4",{}).get("shares",{}).is_empty():
		return {}
	# The old transfer providers were explicitly registered. A matching
	# suffix on an unknown fragment is never proof of an empty transfer.
	var transfers := ["E3.personnel","E5.personnel","H3.personnel"]
	if saved.versions.has("H5"): transfers.append("H5.personnel")
	for name in transfers:
		if owners.get(name,{})!={}: return {}
	var agenda: Dictionary = saved.agenda
	for name in transfers+["E5"]:
		if not preload("../runtime/agenda.gd").WorkScope.matches(name,{},agenda.generation,agenda.jobs,agenda.results): return {}
	for meta in saved.get("world",{}).get("segments",[]):
		var block: Dictionary = storage.chunk.call(saved.battle,meta.key)
		if not block.get("records") is Array:
			return {}
		for event in block.records:
			for patch in event.patch.values():
				if patch.get("origin")=="E5" or patch.get("kind")=="device" or patch.has("functions"):
					return {}
			for message in event.mail:
				if message.recipient=="E5" or message.from=="E5":
					return {}
	var next := saved.duplicate(true)
	for name in transfers: next.owners.erase(name)
	var address: Dictionary = saved.get("buildings",{}).get("address",{})
	var id: String = content.get("modules",{}).get("C2",{}).get("campaign","")
	if address.is_empty() and id!="":
		address = {"id":id,"location":""}
	next.versions.E5 = 3
	next.owners.E5 = {"version":3,"last":{},"samples":{"clocks":{},"buffers":{}},"exposure":{},"emissions":{},
		"point":saved.point.seq,"campaign":{"version":1,"address":address,"prior":{},"seed":{}}}
	next.empty_evidence["E2.portions"] = "E5"
	next.empty_evidence["E3.equipment"] = "E5"
	return next

static func compatible(content: Dictionary, opening: Dictionary) -> bool:
	return opening.has("items") and opening.items==content.entities.get("E5",{})

static func _issued(evidence: Callable, item: String, ref: Array) -> bool:
	return evidence.call("effect",{"subject":item,"effect":ref}).get("matched",false)

static func consistent(data: Dictionary, evidence: Callable) -> bool:
	var basis: Dictionary = evidence.call("boundary",{})
	if basis.is_empty() or basis.pending or data.get("point")!=basis.point.seq: return false
	for key in data.exposure:
		var source = JSON.parse_string(key)
		if not source is Array or source.is_empty() or not source[0] is String: return false
		if not _issued(evidence,source[0],data.exposure[key].reply.confirmed): return false
	for output in data.emissions.values():
		if not _issued(evidence,output.item,output.effect): return false
	for buffer in data.samples.buffers.values():
		for sample in buffer.items:
			if not _issued(evidence,sample.item,sample.effect): return false
	return true

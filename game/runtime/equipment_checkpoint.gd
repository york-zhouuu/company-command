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
	for name in owners:
		if name.ends_with(".personnel") and owners[name]!={}:
			return {}
	for token in saved.get("agenda",{}).get("generation",{}):
		var key = JSON.parse_string(token)
		if key is Array and (key.front()=="E5" or str(key.front()).ends_with(".personnel")):
			return {}
	for meta in saved.get("world",{}).get("segments",[]):
		var block: Dictionary = storage.chunk(saved.battle,meta.key)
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
	for name in owners:
		if name.ends_with(".personnel"):
			next.owners.erase(name)
	var address: Dictionary = saved.get("buildings",{}).get("address",{})
	var id: String = content.get("modules",{}).get("C2",{}).get("campaign","")
	if address.is_empty() and id!="":
		address = {"id":id,"location":""}
	next.versions.E5 = 3
	next.owners.E5 = {"version":3,"last":{},"samples":{"clocks":{},"buffers":{}},"exposure":{},"emissions":{},
		"point":saved.point[1],"campaign":{"version":1,"address":address,"prior":{},"seed":{}}}
	next.owners["E2.portions"] = {"version":1,"requests":{}}
	next.owners["E3.equipment"] = {"version":1,"jobs":{}}
	return next

static func compatible(content: Dictionary, world) -> bool:
	var initial: Dictionary = world.entry(1).get("patch",{})
	var seed: Dictionary = content.entities.get("E5",{})
	for id in initial:
		if initial[id].get("origin")=="E5" and not seed.has(id):
			return false
	for id in seed:
		var actual: Dictionary = initial.get(id,{})
		if actual.get("origin")!="E5":
			return false
		for key in seed[id]:
			if actual.get(key)!=seed[id][key]:
				return false
	return true

static func consistent(saved: Dictionary, world) -> bool:
	var data: Dictionary = saved.owners.get("E5",{})
	var pending: Dictionary = saved.owners.get("E2.portions",{}).get("requests",{})
	if data.get("point")!=world.cursor().seq or not world.mail("E5").is_empty():
		return false
	for job in saved.agenda.jobs.values():
		if job.owner=="E2.portions" and pending.get(job.id)!=job.data:
			return false
		if job.owner=="E3.equipment":
			var work: Dictionary = saved.owners["E3.equipment"].jobs.get(job.data.job,{})
			if work.get("status")!="working" or work.ticket.id!=job.id:
				return false
	for key in data.get("exposure",{}):
		var source = JSON.parse_string(key)
		var record: Dictionary = data.exposure[key]
		if not source is Array or not world.owned_effect("E5",source[0],record.reply.confirmed):
			return false
	for output in data.get("emissions",{}).values():
		if not world.owned_effect("E5",output.item,output.effect):
			return false
	for buffer in data.get("samples",{}).get("buffers",{}).values():
		for sample in buffer.items:
			if not world.owned_effect("E5",sample.item,sample.effect):
				return false
	return true

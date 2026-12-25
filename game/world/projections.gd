extends RefCounted
## These interfaces never expose issuance, publication or another owner's raw reader.
class AtPoint:
	var _source: WeakRef
	func _init(source) -> void:
		_source = weakref(source)
	func cursor() -> Dictionary:
		return _source.get_ref().cursor()
	func valid_point(cut: Dictionary) -> bool:
		return _source.get_ref().valid_point(cut)
	func row_at(id: String, cut: Dictionary) -> Dictionary:
		return _source.get_ref().row_at(id,cut)
	func location(id: String, cut: Dictionary) -> Dictionary:
		return _source.get_ref().location(id,cut)

class Location extends AtPoint:
	func entry(seq: int) -> Dictionary:
		return _source.get_ref().entry(seq) if seq == 1 else {}
	func derived_from(id: String, cut: Dictionary) -> Array:
		return _source.get_ref().derived_from(id,cut)

class Structure extends AtPoint:
	func subject_present(id: String) -> bool:
		return _source.get_ref().subject_present(id)
	func register_physics(solver, catalog, precision: float) -> void:
		_source.get_ref().register_physics("H2",solver,catalog,precision)
	func supports_at(ref: Array, at: int) -> bool:
		var world = _source.get_ref()
		for seq in range(world.cursor().seq,0,-1):
			var event: Dictionary = world.entry(seq)
			if event.is_empty(): return false
			for group in event.effects.values():
				var lead: Dictionary = group.intent.front()
				if lead.owner=="H2" and lead.record.has("measures"):
					return event.at==at and group.ref==ref
		return ref.is_empty() and at==0
	func matches(motion: Dictionary, held: Dictionary, contacts: Callable) -> bool:
		var solver = _source.get_ref().collective
		return (motion.is_empty() and held.is_empty()) if solver==null else solver.matches_structure(motion,held,contacts)
	func stop(reason: String) -> void:
		_source.get_ref().collective.fault = reason

class Fleet:
	var _source: WeakRef
	var _cabin: Callable
	var now: int:
		get: return _source.get_ref().now
	var _split
	func _init(source,cabin: Callable,split) -> void:
		_split = split
		_source = weakref(source)
		_cabin = cabin
	func cursor() -> Dictionary:
		return _source.get_ref().cursor()
	func export_origins(_names: Array) -> Dictionary:
		return _source.get_ref().export_origins(["H3"])
	func fixed():
		var source = _source.get_ref()
		return source.access("H3",{"ids":source.origin_ids("H3")})
	func returned(subject: String,source: Array,at: int,transfer: Dictionary) -> bool:
		var world = _source.get_ref()
		if world==null or source.size()!=2 or not source[0] is int or not world.owned_effect("H3",subject,source): return false
		var event: Dictionary = world.entry(source[0])
		if event.get("at")!=at: return false
		for group in event.effects.values():
			if group.ref!=source: continue
			for part in group.intent:
				if part.owner=="H3" and part.subject==subject and transfer in part.record.get("returned",[]): return true
		return false

	func delivered(key: String,data: Dictionary,answer: Dictionary) -> bool:
		var world = _source.get_ref()
		if world==null or answer.get("generation")!=1: return false
		var delivery := JSON.stringify([key,data.actor,"delivered_work","1"])
		var row: Dictionary = world.result(delivery)
		if row.is_empty() or row.at!=answer.at or row.result.ref!=answer.get("effect"): return false
		for part in row.result.intent:
			if part.key==delivery and part.owner=="H3" and part.subject==data.actor and part.origin==data.source:
				return part.contacts==[{"target":data.target,"action":data.measure}]
		return false

	func matches_recovery(root: String, proof: Dictionary) -> bool:
		return _source.get_ref().matches_recovery(root,proof)
	func current_recovery(root: String,proof: Dictionary) -> bool:
		var world = _source.get_ref()
		if world==null or not world.live: return false
		var key: String = proof.get("motion",proof.get("receipt",""))
		var basis: Dictionary = world.result(key)
		if key=="" or basis.is_empty() or basis.result.get("physical",{}).has("stopped"): return false
		var actual: String = proof.get("operator","")
		var actor := false
		var committed := false
		var moved := {}
		for part in basis.result.intent:
			if part.owner=="E3" and part.subject in [root,proof.get("tractor","")]:
				var path: Array = part.paths.get(part.subject,[])
				if not path.is_empty() and path.back().at==proof.at: moved[part.subject] = path.back().point
			if part.owner=="E3" and part.key==key and part.subject==actual and part.record.get("actor")==actual:
				if part.record.has("stationary"):
					if not proof.has("zone") or part.record.from!=proof.at or part.record.to!=proof.at: return false
					for id in part.record.stationary:
						var row: Dictionary = world.row_at(id,{"at":proof.at,"seq":basis.seq-1,"run":world.run})
						if not row.get("present",false) or row.get("placement",{}).get("point")!=part.record.stationary[id]: return false
						moved[id] = part.record.stationary[id]
				actor = (not proof.has("recipient") or proof.recipient in part.record.team) and part.record.get("zone")==proof.get("zone")
				if proof.get("completed")=="received":
					actor = actor and proof.has("rear") and part.record.get("rear")==proof.rear and proof.rear.get("action")==part.record.get("work")
			if part.owner=="H3" and part.subject==root and part.record.get("operator")==actual:
				committed = part.record.get("zone")==proof.get("zone") and part.record.effect==proof.get("source","receive") and part.record.get("rear")==proof.get("rear") and part.record.get("recipient")==proof.get("recipient")
		if not actor or not committed or world.latest_placement(root)>basis.seq: return false
		if proof.has("motion") and moved.get(root)!=proof.point: return false
		if proof.get("source")=="tow":
			var tractor: String = proof.tractor
			if not proof.attached or world.latest_placement(tractor)>basis.seq: return false
			var where: Dictionary = world.location(tractor,world.cursor())
			if where.is_empty() or moved.get(tractor)!=where.point or where.point.distance_to(proof.point)>proof.coupling: return false
		return true
	func seat(actor: String) -> String:
		var world = _source.get_ref()
		var point: Dictionary = world.cursor()
		var host: String = world.row_at(actor,point).get("placement",{}).get("host","")
		return host if host!="" and member(host,actor,point)=="person" else ""
	func member(host: String,id: String,cut: Dictionary) -> String:
		var world = _source.get_ref()
		if world==null or not world.valid_point(cut): return ""
		var row: Dictionary = world.row_at(host,cut)
		if row.get("origin")!="H3" or id not in row.get("members",[]): return ""
		return world.row_at(id,cut).get("kind","")
	func measure(root: String,cut: Dictionary,through := -1,tracks := []) -> Dictionary:
		var world = _source.get_ref()
		if world==null or not world.valid_point(cut): return {"error":"obsolete"}
		var row: Dictionary = world.row_at(root,cut)
		if row.get("origin")!="H3" or row.kind!="vehicle": return {"error":"missing_host"}
		if cut!=world.cursor(): return {"error":"expired_curve"}
		var pressure: Dictionary = row.hull.pressure.duplicate(true)
		for m in world.mail("H3"):
			if m.data.type!="pressure" or m.at!=cut.at: continue
			if m.subject!=root and world.row_at(m.subject,cut).get("placement",{}).get("host")!=root: continue
			pressure[JSON.stringify([m.subject,m.data.basis.part])] = m.data.basis
		if through>=0:
			if through<=cut.at or tracks.any(func(t):return not _split.transit(root,t)): return {"error":"expired_curve"}
			var measured_tracks := tracks.duplicate(true)
			for track in measured_tracks: track.approach = _split.approaching(track.source,track.slot)
			return _cabin.call(root,row.hull.model,cut,through,measured_tracks,pressure,world.vehicle_models())
		var measured := {"inside":{},"rays":{},"cut":cut.duplicate(),"rows":{}}
		if pressure.is_empty() and row.hull.sources.is_empty(): return measured
		var scene: Dictionary = _cabin.call(root,row.hull.model,cut,-1,[],{},world.vehicle_models())
		if scene.has("error"): return scene
		for source in row.hull.sources.values():
			for room in source.rooms:
				if source.rooms[room]>0: measured.inside[room] = scene.inside.get(room,{})
		for part in pressure:
			if pressure[part].get("change")=="end": continue
			var path := preload("../spatial/vehicle_contact.gd").trace(scene,pressure[part],[])
			if path.has("error"): return path
			measured.rays[part] = path
		return measured
	func notify(group,root: String,id: String,kind: String,cut: Dictionary,ref: String,value := {}) -> bool:
		var world = _source.get_ref()
		if world==null or not world.valid_point(cut) or world.cursor()!=cut or group.subject!=root: return false
		var vehicle: Dictionary = world.row_at(root,cut)
		if vehicle.get("origin")!="H3" or vehicle.kind!="vehicle": return false
		var letters := []
		if kind=="exposure":
			var prior: Dictionary = vehicle.hull.loads.get(ref,{})
			if value.get("subject")!=id or value.part!=ref: return false
			if value.change=="end":
				if prior.get("subject")!=id or prior.since!=value.from or prior.to!=value.to or value.load!=0.0: return false
			else:
				if value.change=="change" and prior.get("since")!=value.from: return false
				if value.change=="begin" and not prior.is_empty(): return false
				var scene := measure(root,cut)
				if scene.has("error"): return false
				var measured := false
				for source in scene.rays:
					if ref!=JSON.stringify(["H3",root,source,id]): continue
					measured = scene.rays[source].layers.any(func(layer):return layer.id==id and layer.kind!="component" and layer.point==value.point)
				for source in vehicle.hull.sources:
					for room in vehicle.hull.sources[source].rooms:
						if ref!=JSON.stringify(["H3",root,JSON.stringify([source,room]),id]): continue
						var record: Dictionary = scene.inside.get(room,{}).get(id,{})
						measured = record.get("point")==value.point and record.get("zones")==value.zones
				var target: String = world.row_at(id,cut).get("kind","")
				if not measured or value.to!=("H4" if target=="person" else "E5"): return false
			letters.append({"recipient":value.to,"data":{"type":"pressure","basis":value.duplicate(true)}})
		elif kind in ["detachment","seat_loss"]:
			if world.row_at(ref,cut).get("placement",{}).get("host")!=root: return false
			if member(ref,id,cut)!=("person" if kind=="seat_loss" else "device"): return false
			if kind=="seat_loss": letters.append({"recipient":"E3","data":{"type":"seat_loss","basis":{"mount":ref}}})
			else:
				var recipients := ["E5"]
				if world.row_at(id,cut).get("geometry",{}).get("physical",false): recipients.append("E3")
				for role in recipients: letters.append({"recipient":role,"data":{"type":"mount_lost","basis":{"mount":ref,"at":cut.at}}})
		else: return false
		return world.notify_bound(group,id,kind,cut,ref,letters)

class Contact:
	var _source: WeakRef
	var _owner: String
	var running: bool:
		get: return _source.get_ref().running
	func _init(world, owner: String) -> void:
		_source = weakref(world)
		_owner = owner
	func physical_source(role: String) -> bool:
		return role == _owner and _source.get_ref().physical_source(role)
	func owned_effect(role: String, subject: String, ref: Array) -> bool:
		return role == _owner and _source.get_ref().owned_effect(role,subject,ref)
	func accepts(data: Dictionary) -> bool:
		var world = _source.get_ref()
		return world.persistable(data) and world.collective != null and world.collective.accepts_material(data)
	func access(role: String, scope: Dictionary):
		return _source.get_ref().access(role,scope) if role == _owner else null

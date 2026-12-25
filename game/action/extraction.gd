extends "../runtime/work.gd"
## One group per publication. Re-read the next tree after every actual release.
## Nothing here survives a public boundary. E2 owns the permanent receipt.
var field
var _walk
var _rescue
var _vehicles
var _gravity
var _contributors := {}
var _withdrawn: Callable
var _scheduled := {}
var _failure := ""

func install(reader, queue, walking, rescue, vehicles, gravity, imports: Dictionary) -> void:
	bind(reader,queue.bind("E3.extraction",self))
	_walk = walking
	_rescue = rescue
	_vehicles = vehicles
	_gravity = gravity
	for role in ["C2","E5","H3","B1","D2"]:
		_contributors[role] = imports[role+".withdrawal"]
	_withdrawn = imports["H3.withdrawn"]

func _tree(request: Dictionary, cut: Dictionary) -> Dictionary:
	var roots: Array = request.get("vehicles",request.get("roots",[request.get("actor","")]))
	var pending := roots.duplicate()
	var owners := {"C2":[],"H3":[],"E5":[]}
	var ids := []
	while not pending.is_empty():
		var id: String = pending.pop_back()
		if id in ids: return {}
		var row: Dictionary = facts.read(id,["kind","members","placement","carriers"],cut).get("facts",{})
		if row.is_empty() or ((id in roots)==row.placement.has("host")): return {}
		match row.kind:
			"person":
				if _rescue.supporting(id) and not request.has("patient"): return {}
				if row.get("carriers",[])!=(request.team if id==request.get("patient") else []): return {}
				owners.C2.append(id)
			"vehicle","component": owners.H3.append(id)
			"device": owners.E5.append(id)
			_: return {}
		ids.append(id)
		pending.append_array(row.get("members",[]))
	var action := {"work":request.work,"roots":roots.duplicate()}
	if request.has("rear"): action.rear = request.effect
	else: action.zone = request.zone
	for field in ["patient","team","revision","term","origin","effect"]:
		if request.has(field): action[field] = request[field]
	return {"action":action,"owners":owners,"ids":ids}

func _proposal(request: Dictionary, cut: Dictionary, name: String) -> Dictionary:
	var batch := _tree(request,cut)
	if batch.is_empty(): return {}
	var action: Dictionary = batch.action
	var lead = facts.begin(name,action.roots.front(),"extraction",cut)
	lead.record.extraction = action
	var work: Dictionary = field.leaving(batch.ids,cut)
	if not work.closing.is_empty(): lead.record.released_controls = work.closing
	if not facts.request_exit(lead): return {}
	for role in batch.owners:
		var targets: Array = batch.owners[role]
		if targets.is_empty() and not (role=="E5" and not work.supplies.is_empty()): continue
		var args := [lead.key,targets,cut]
		if role=="E5": args.append(work.supplies)
		if role=="H3": args.append_array([action.roots.front(),request.effect])
		if not _contributors[role].callv(args):
			facts.discard_exit(lead)
			return {}
	for role in ["D2","B1"]:
		if not _contributors[role].call(lead.key,batch.ids,cut):
			facts.discard_exit(lead)
			return {}
	return {"group":lead,"ids":batch.ids,"action":action}

func collect(cut: Dictionary, _serial: int) -> String:
	if _failure!="": return _failure
	if not _scheduled.is_empty(): return ""
	var requests: Array = _rescue.handoffs(cut)+_vehicles.handoffs(cut)+_walk.handoffs(cut)
	for request in requests:
		var name := JSON.stringify(["withdrawal",cut.seq,cut.at,request.work])
		if result(name).status!="absent": continue
		var batch := _proposal(request,cut,name)
		if batch.is_empty(): continue
		_scheduled = batch
		var ticket := submit(name,cut.at,{"work":request.work})
		if ticket.status!="scheduled":
			facts.discard_exit(batch.group)
			_scheduled = {}
			return "E3/extraction/"+ticket.status
		break
	return ""

func prepare(job: Dictionary, _at: int) -> Dictionary:
	if _scheduled.is_empty() or basis(job)!=facts.cursor(): return reject("stale_extraction")
	return {"group":_scheduled.group}

func settled(_job: Dictionary, reply: Dictionary) -> void:
	var batch := _scheduled
	facts.discard_exit(batch.group)
	_scheduled = {}
	if reply.status in ["applied","already_applied"]:
		if batch.action.has("effect"): _withdrawn.call(batch.action.roots,reply.effect)
		field.departed(batch.ids,reply,batch.group.record.get("released_controls",{}))
		_gravity.departed(batch.ids)
		_rescue.departed(batch.ids)
	elif reply.status not in ["conflict","stale_extraction","obsolete","stale_condition","stale_target"]:
		_failure = "E3/extraction/"+reply.status

func close() -> void:
	if facts!=null: facts.revoke()
	_scheduled.clear()
	_contributors.clear()
	_withdrawn = Callable()
	_rescue = null
	_walk = null
	_vehicles = null
	_gravity = null
	field = null

extends RefCounted
## C2. Campaign identity is independent of both a site and a post.
const Body = preload("../health/body.gd")
var medical = preload("../resources/medical_catalog.gd").new()
var actors := {}
var campaign := ""
var previous := {}
var bindings := {}
var _arrivals := {}
var _reader
var _channel
var _active := {}
var battle: String
var branch: String

func open(content: Dictionary, store, match_id: String, lineage: String, saved: Dictionary) -> String:
	battle = match_id
	branch = lineage
	var modules: Dictionary = content.get("modules",{})
	var error: String = medical.freeze(modules.get("G6",{}).get("medical",{}))
	if error!="":
		return "G6/"+error
	var people: Dictionary = modules.get("C2",{})
	campaign = modules.get("E1",{}).get("campaign",{}).get("id",people.get("campaign",""))
	if people.get("campaign",campaign)!=campaign:
		return "C2/campaign_mismatch"
	var roster: Dictionary = content.entities.get("C2",{}).duplicate()
	for actor in people.get("reinforcements",{}):
		var reserve: Dictionary = people.reinforcements[actor]
		if roster.has(actor) or not reserve.get("at") is int or reserve.at<=0 or not reserve.get("body") is Dictionary:
			return "C2/invalid_reserve"
		roster[actor] = reserve.body.duplicate(true)
		_arrivals[actor] = {"at":reserve.at,"row":roster[actor]}
	var restoring := not saved.is_empty()
	var archive: Dictionary = {} if restoring else store.campaign.call(campaign)
	if archive.has("error"):
		return archive.error
	var prior: Dictionary = saved.get("owners",{}).get("H4",{}).get("prior",{})
	for actor in roster:
		var row: Dictionary = roster[actor]
		var id: String = row.get("identity","")
		var profile: String = people.get("bodies",{}).get(id,"")
		if id=="" or id in actors.values() or row.has("injuries") or row.has("body_limits"):
			return "C2/invalid_body_owner/"+actor
		if not medical.bodies.has(profile) or not medical.bodies[profile].poses.has(row.get("pose")):
			return "G6/unbound_body/"+id
		if not row.has("mass") or row.mass<=0:
			return "C2/missing_mass/"+id
		actors[actor] = id
		bindings[actor] = profile
		if restoring:
			if not prior.get(id) is int:
				return "C2/missing_person_revision"
			previous[id] = prior[id]
			continue
		var record: Dictionary = archive.people.get(id,{})
		previous[id] = record.get("revision",0)
		var state := Body.initial(profile,medical.version)
		var rule: Dictionary = medical.bodies[profile]
		if not record.is_empty():
			var interval = people.get("elapsed",{}).get(id,0)
			if not interval is int or interval<0 or record.get("profile")!=profile or record.get("catalog")!=rule or record.get("version")!=medical.version:
				return "C2/missing_continuity/"+id
			state = record.body.duplicate(true)
			var onboard: Dictionary = record.get("vehicle",{})
			if onboard.get("destination")=="place" and onboard.location!=modules.get("E1",{}).get("campaign",{}).get("location"):
				return "C2/person_at_other_site/"+id
			if onboard.get("trapped",false) or not state.pressure.is_empty():
				if onboard.is_empty() or row.get("placement",{}).get("host")!=onboard.seat or _arrivals.has(actor):
					return "C2/unresolved_custody/"+id
				# Only an immediate return to the same source can rebind an
				# active exposure without inventing an off-site care history.
				for key in state.pressure.keys():
					var origin = JSON.parse_string(key)
					if interval!=0 or modules.get("H3",{}).get("elapsed",{}).get(onboard.id,0)!=0 or not origin is Array or origin.size()!=4 or origin[0]!="H3" or origin[1]!=onboard.id:
						return "C2/missing_exposure_interval/"+id
					state.pressure.erase(key)
			if state.dead: return "C2/unavailable/"+id
			# Only an already supplied, witnessed transfer can outlast
			# the attendance. Holding by hand ends with the old action.
			for key in state.support.keys():
				var aid: Dictionary = state.support[key]
				if not aid.has("custody"):
					state.support.erase(key)
				else:
					aid.until -= state.at
			state.last = []
			state.at = 0
			Body.advance(state,rule,interval)
			Body.finish(state,rule)
			if state.dead:
				return "C2/deceased_between_battles/"+id
			for aid in state.support.values():
				aid.until -= interval
			state.at = 0
		row.injuries = state
		row.body_limits = {"physical":Body.limits(state,rule)}
	return ""

func seal(reader, proof: Dictionary) -> Dictionary:
	if campaign=="":
		return {}
	var records := {}
	for actor in actors:
		var id: String = actors[actor]
		var snapshot: Dictionary = reader.last_present(actor,["injuries"])
		if snapshot.status=="absent" and _arrivals.has(actor):
			continue
		var state: Dictionary = snapshot.get("facts",{}).get("injuries",{})
		if state.is_empty():
			return {"error":"missing_attendance"}
		var profile: Dictionary = medical.bodies[state.profile]
		Body.advance(state,profile,snapshot.point.at)
		Body.finish(state,profile)
		records[id] = {"body":state,"revision":previous[id]+1,"battle":battle,"branch":branch,
			"actor":actor,"version":medical.version,"catalog":profile,"profile":state.profile}
		var seat: Dictionary = proof.get("aboard",{}).get(id,{})
		if not seat.is_empty():
			var vehicle: Dictionary = proof.vehicles[seat.vehicle]
			records[id].vehicle = {"id":seat.vehicle,"seat":seat.seat,"trapped":seat.trapped,
				"destination":vehicle.destination,"location":proof.address.get("location","")}
	return {"id":campaign,"people":records}

func expected(actor: String) -> bool:
	return _arrivals.has(actor)

func install(reader, queue) -> void:
	_reader = reader
	_channel = queue.bind("C2.attendance",self)

func collect() -> void:
	for actor in _arrivals:
		if _active.has(actor):
			continue
		var entry: Dictionary = _arrivals[actor]
		var ticket: Dictionary = _channel.plan(actor,0,entry.at,entry.row)
		if ticket.status=="scheduled":
			_active[actor] = "pending"

func prepare(job: Dictionary, at: int) -> Dictionary:
	var data: Dictionary = job.data.duplicate(true)
	var state: Dictionary = data.injuries
	var profile: Dictionary = medical.bodies[state.profile]
	Body.advance(state,profile,at)
	Body.finish(state,profile)
	if state.dead:
		return {"result":{"status":"unavailable"}}
	data.body_limits.physical = Body.limits(state,profile)
	var draft = _reader.begin(job.id,job.id,"deployment",_reader.cursor())
	draft.create(job.id,data)
	return {"group":draft}

func settled(job: Dictionary, reply: Dictionary) -> void:
	_active[job.id] = reply.status

func capture() -> Dictionary:
	return {"active":_active.duplicate(),"actors":actors.duplicate(),"prior":previous.duplicate()}

func restore(saved: Dictionary) -> bool:
	if saved.get("actors")!=actors or saved.get("prior")!=previous or not saved.get("active") is Dictionary:
		return false
	for actor in saved.active:
		if not _arrivals.has(actor) or _channel.result(actor).status!=saved.active[actor]:
			return false
	_active = saved.active.duplicate()
	return true

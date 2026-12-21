extends RefCounted
const Deadlines = preload("../core/deadlines.gd")
## D1 issues a non-transferable input at actor binding. No request may name its
## own signer or carry an "approved" boolean.
const Data = preload("../world/contract.gd")
const Track = preload("../world/trajectory.gd")
var _joint := {}
# A late result may be the first answer from that signer that we ever see.
# Keep the serial through the appointment, even after a shorter choice expires.
var _versions := {}
var _expiry := -1
var _attending: Callable
var _term_for: Callable
var _votes := {}
var _delegations := {}
var _facts
var _active: Callable

func _init(port, active: Callable, attending: Callable, term_for: Callable) -> void:
	_term_for = term_for
	_attending = attending
	_facts = port
	_active = active

func reservation_authority() -> Dictionary:
	return {"contribute":contribute,"agreement":agreement,"authorized_scope":authorized_scope,
		"joint_until":joint_until,"release_motion":release_motion,
		"term":_term,"wait_version":_wait_version}

func bind_decisions(proof: Dictionary, role: String, changed: Callable, wait: Callable) -> Dictionary:
	if role not in ["C1","C3"] or not Data.plain(proof):
		return {}
	var grant: Dictionary = _attending.call(proof,role)
	if grant.is_empty():
		return {}
	var signer := {"actor":grant.actor,"term":grant.term,"until":grant.until,"role":role,"proof":proof.duplicate(true)}
	return {"transfer":_respond.bind(signer),"delegate":_delegate.bind(signer),"joint":_choose.bind(signer,changed),
		"wait_here":_wait_here.bind(signer,wait)}

func _term(actor: String) -> int:
	return _term_for.call(actor).get("term",0)

func _wait_version(actor: String, action: String, vote: Dictionary) -> bool:
	return _matches_version("wait",action,actor,vote) and vote.until > 0 and _versions[_version_key("wait",action,actor)].get("wait_until") == vote.until

func _wait_here(action: String, revision: int, until: int, signer: Dictionary, wait: Callable) -> String:
	if not _current(signer) or not _facts.accepting_input() or action.is_empty() or until < 0 or until >= signer.until:
		return "unavailable"
	if not _newer("wait",action,signer,revision):
		return "obsolete"
	var vote := {"revision":revision,"term":signer.term,"until":until}
	var status: String = wait.call(signer.actor,action,vote)
	if status in ["scheduled","cancelled"]:
		var serial := _remember("wait",action,signer,revision)
		serial.wait_until = until
	return status

func _current(signer: Dictionary) -> bool:
	if not _active.call() or not Deadlines.before(_facts.cursor().at,signer.until):
		return false
	var current: Dictionary = _attending.call(signer.proof,signer.role)
	if current.get("actor") != signer.actor or current.get("term") != signer.term:
		return false
	signer.until = mini(signer.until,current.until)
	signer.known = current.known
	return true

static func _version_key(kind: String, id: String, actor: String) -> String:
	return JSON.stringify([kind,id,actor])

func _newer(kind: String, id: String, signer: Dictionary, revision: int) -> bool:
	var last: Dictionary = _versions.get(_version_key(kind,id,signer.actor),{})
	return revision >= 0 and (last.get("term") != signer.term or revision > last.revision)

func _record(kind: String, id: String, signer: Dictionary, revision: int) -> bool:
	if not _newer(kind,id,signer,revision):
		return false
	_remember(kind,id,signer,revision)
	return true

func _remember(kind: String, id: String, signer: Dictionary, revision: int) -> Dictionary:
	var key := _version_key(kind,id,signer.actor)
	var end: int = _term_for.call(signer.actor).get("until",9223372036854775807) - 1
	_versions[key] = {"term":signer.term,"until":end,"revision":revision}
	_note_expiry(end)
	return _versions[key]

func _respond(slot: String, permit: String, holder: String, recipient: String, agree: bool, revision: int, signer: Dictionary) -> String:
	var actor: String = signer.actor
	if not _current(signer) or not _facts.accepting_input() or not actor in [holder, recipient] or holder == recipient:
		return "not_authorized"
	var current: Dictionary = _facts.read(slot, ["reservation"])
	var grant: Dictionary = current.get("facts", {}).get("reservation", {})
	if grant.get("token") != permit or grant.holder != holder or not Deadlines.through(_facts.cursor().at,grant.until):
		return "obsolete"
	var key := JSON.stringify([slot, permit, holder, recipient])
	if not _record("transfer",key,signer,revision):
		return "obsolete"
	if not _votes.has(key):
		_votes[key] = {}
	if agree:
		var until := mini(grant.until,signer.until - 1)
		_votes[key][actor] = {"seq":_facts.cursor().seq,"term":signer.term,"until":until,"revision":revision}
		_note_expiry(until)
	else:
		_votes[key].erase(actor)
		if _votes[key].is_empty():
			_votes.erase(key)
	return "recorded"

func contribute(job: Dictionary, grant: Dictionary, point: Dictionary):
	var input: Dictionary = job.data
	var key := JSON.stringify([input.slot, grant.token, grant.holder, input.actor])
	var consent: Dictionary = _votes.get(key, {})
	if not grant.order.is_empty() or not grant.personal or grant.holder == input.actor:
		return null
	var proof = _facts.begin(job.id, input.slot, "transfer_consent", point)
	for actor in [grant.holder, input.actor]:
		if not consent.has(actor) or not Deadlines.through(_facts.cursor().at,consent[actor].until) or _term_for.call(actor).get("term") != consent[actor].term:
			return null
		var duty: Dictionary = proof.read(actor, ["duties"])
		if not duty.has("duties"):
			return null
		for promise in duty.duties:
			if promise.get("exclusive", false) or promise.get("resource") == input.slot:
				return null
		proof.cause(consent[actor].seq)
	proof.require("D2")
	return proof

# Only an authorized decision owner receives this input. A proposal naming
# an actor cannot issue advance permission on the actor's behalf.
func _delegate(action: String, revision: int, limits: Dictionary, advance: Dictionary, until: int, signer: Dictionary) -> String:
	var actor: String = signer.actor
	if not _current(signer) or not _facts.accepting_input() or not _facts.read(actor, ["identity"]).has("facts") or action.is_empty():
		return "unavailable"
	var key := JSON.stringify([actor, action])
	if not Data.plain([limits, advance]):
		return "invalid_request"
	until = mini(until,signer.until - 1)
	var scope := limits.duplicate(true)
	scope.erase("advance")
	if not advance.is_empty():
		if until < _facts.cursor().at or not advance.get("rooms") is Array or not advance.has("risk") or not advance.has("delay"):
			return "invalid_request"
		scope.advance = advance.duplicate(true)
		scope.advance.by_agent = true
	if not _record("delegate",key,signer,revision):
		return "obsolete"
	if advance.is_empty():
		_delegations.erase(key)
	else:
		_delegations[key] = {"actor":actor,"revision":revision,"term":signer.term,"until":until,"scope":scope}
		_note_expiry(until)
	return "recorded"

func authorized_scope(actor: String, action: String, choice: Dictionary, through: int) -> Dictionary:
	var base: Dictionary = choice.get("scope", {}).duplicate(true)
	base.erase("advance")
	var record: Dictionary = _delegations.get(JSON.stringify([actor, action]), {})
	if record.is_empty() or not Deadlines.through(maxi(through,_facts.cursor().at),record.until) or record.revision != choice.get("delegation") or _term_for.call(actor).get("term") != record.term:
		return base
	var selected: Dictionary = record.scope.duplicate(true)
	selected.erase("advance")
	return record.scope.duplicate(true) if selected == base else base

# One shared intent per action. Scheduling generations belong to E3.
static func _valid_intent(intent: Dictionary) -> bool:
	if intent.get("actor") == intent.get("slot") or intent.size() != 7 or not intent.get("enter") is bool or not intent.get("area") is AABB or not intent.area.has_volume():
		return false
	for key in ["actor","slot","method"]:
		if not intent.get(key) is String or intent[key].is_empty():
			return false
	if not intent.get("participants") is Array or intent.participants.is_empty() or not intent.get("cargo") is Array:
		return false
	var seen := {}
	seen[intent.actor] = true
	seen[intent.slot] = true
	for id in intent.participants + intent.cargo:
		if not id is String or id.is_empty() or seen.has(id):
			return false
		seen[id] = true
	return true

static func _participant(intent: Dictionary, actor: String) -> bool:
	return actor == intent.actor or actor in intent.participants

func _choose(id: String, revision: int, until: int, intent: Dictionary, max_risk: float, signer: Dictionary, changed: Callable) -> String:
	if not _current(signer) or not _facts.accepting_input():
		return "unavailable"
	if id.is_empty() or revision < 0 or not Data.plain(intent) or not is_finite(max_risk) or max_risk < 0:
		return "invalid_request"
	# A personal action id cannot address a solo movement ticket.
	id = "joint/" + id
	var actor: String = signer.actor
	var action: Dictionary = _joint.get(id,{})
	if intent.is_empty():
		if not _record("joint",id,signer,revision):
			return "obsolete"
		if not action.is_empty() and action.votes.erase(actor):
			if action.votes.is_empty():
				_joint.erase(id)
			changed.call(id)
		return "withdrawn"
	if not _valid_intent(intent) or not _participant(intent,actor):
		return "invalid_request"
	for member in [intent.actor,intent.slot] + intent.participants + intent.cargo:
		if member != actor and member not in signer.known:
			return "not_authorized"
	if not action.is_empty() and action.intent != intent:
		return "conflict"
	until = mini(until,signer.until - 1)
	if until <= _facts.cursor().at:
		return "expired"
	if not _record("joint",id,signer,revision):
		return "obsolete"
	if action.is_empty():
		action = {"intent":intent.duplicate(true),"votes":{}}
	action.votes[actor] = {"revision":revision,"term":signer.term,"until":until,"max_risk":max_risk}
	_joint[id] = action
	_note_expiry(until)
	changed.call(id)
	return "recorded"

# E3 consumes this privately. An individual answer never reveals another vote.
func agreement(id: String) -> Dictionary:
	var action: Dictionary = _joint.get(id,{})
	if action.is_empty():
		return {}
	var limit := 9223372036854775807
	var risk := INF
	for actor in [action.intent.actor] + action.intent.participants:
		var vote: Dictionary = action.votes.get(actor,{})
		if vote.is_empty() or _term_for.call(actor).get("term") != vote.term:
			return {}
		limit = mini(limit,vote.until)
		risk = minf(risk,vote.max_risk)
	if not Deadlines.through(_facts.cursor().at,limit):
		return {}
	return {"intent":action.intent,"until":limit,"risk":risk}

# All bounds are in world space, including paths starting inside a slot.
static func _inside(intent: Dictionary, path: Array, frame: Transform3D) -> bool:
	if not Track.valid(path):
		return false
	var local: bool = path.front().has("host")
	if local and (intent.enter or path.front().host != intent.slot):
		return false
	for knot in path:
		if not intent.area.has_point(frame * knot.point if local else knot.point):
			return false
	return true

static func _matches(intent: Dictionary, task: Dictionary, frame: Transform3D) -> bool:
	var choice: Dictionary = task.choice
	if task.actor != intent.actor or task.slot != intent.slot or task.enter != intent.enter or choice.get("method") != intent.method:
		return false
	if choice.get("participants") != intent.participants or not choice.get("together") is Dictionary or choice.together.size() != intent.participants.size():
		return false
	if not _inside(intent,task.samples,frame) or (not task.enter and not intent.area.has_point(task.target.point)):
		return false
	for actor in intent.participants:
		if not choice.together.get(actor) is Array or not _inside(intent,choice.together[actor],frame):
			return false
	var cargo := []
	for item in choice.get("cargo",[]):
		if not item is Dictionary:
			return false
		cargo.append(item.get("id"))
	return cargo == intent.cargo

func joint_until(id: String, task: Dictionary, risk: float, limit: int, frame: Transform3D) -> int:
	var action: Dictionary = _joint.get(id,{})
	if task.choice.get("participants",[]) == [] and task.choice.get("together",{}) == {}:
		return limit if action.is_empty() else -1
	var decision := agreement(id)
	if decision.is_empty() or task.choice.get("action",id) != id or not _matches(decision.intent,task,frame):
		return -1
	if not is_finite(risk) or risk < 0 or risk > decision.risk:
		return -1
	return mini(limit,decision.until)

func release_motion(id: String) -> void:
	_joint.erase(id)

func _note_expiry(until: int) -> void:
	if _expiry < 0 or until < _expiry:
		_expiry = until

func expire(at: int) -> void:
	if _expiry < 0 or at <= _expiry:
		return
	_expiry = -1
	for book in [_joint,_votes]:
		for key in book.keys():
			var decisions: Dictionary = book[key].votes if is_same(book,_joint) else book[key]
			for actor in decisions.keys():
				var end: int = decisions[actor].until
				if not Deadlines.through(at,end):
					decisions.erase(actor)
				else:
					_note_expiry(end)
			if decisions.is_empty():
				book.erase(key)
	for table in [_delegations,_versions]:
		for key in table.keys():
			if not Deadlines.through(at,table[key].until):
				table.erase(key)
			else:
				_note_expiry(table[key].until)

func capture() -> Dictionary:
	return {"votes":_votes.duplicate(true),"delegations":_delegations.duplicate(true),
		"joint":{"version":3,"records":_joint.duplicate(true),"versions":_versions.duplicate(true)}}

func _valid_vote(row) -> bool:
	if not row is Dictionary or not row.get("term") is int or row.term < 1 or not row.get("until") is int or row.until < 0:
		return false
	if not row.get("revision") is int or row.revision < 0:
		return false
	_note_expiry(row.until)
	return true

func _matches_version(kind: String, id: String, actor: String, row) -> bool:
	if not _valid_vote(row):
		return false
	var serial: Dictionary = _versions.get(_version_key(kind,id,actor),{})
	return serial.get("term") == row.term and serial.revision == row.revision and serial.until >= row.until

func restore(state: Dictionary) -> bool:
	if not state.get("votes") is Dictionary or not state.get("delegations") is Dictionary:
		return false
	var saved = state.get("joint",{"version":1,"records":{}})
	if not saved is Dictionary or not saved.get("records") is Dictionary or saved.get("version") not in [1,2,3]:
		return false
	if saved.version < 3:
		return saved.records.is_empty() and state.votes.is_empty() and state.delegations.is_empty()
	if not saved.get("versions") is Dictionary:
		return false
	for key in saved.versions:
		if not key is String or not _valid_vote(saved.versions[key]):
			return false
	_versions = saved.versions.duplicate(true)
	for id in saved.records:
		var action = saved.records[id]
		if not id is String or not id.begins_with("joint/") or not action is Dictionary or not action.get("intent") is Dictionary or not _valid_intent(action.intent):
			return false
		if not action.get("votes") is Dictionary or action.votes.is_empty():
			return false
		for actor in action.votes:
			var vote = action.votes[actor]
			if not actor is String or not _participant(action.intent,actor) or not _matches_version("joint",id,actor,vote):
				return false
			if not vote.get("max_risk") is float or not is_finite(vote.max_risk) or vote.max_risk < 0:
				return false
	for key in state.votes:
		var pair = state.votes[key]
		if not key is String or not pair is Dictionary:
			return false
		for actor in pair:
			var vote = pair[actor]
			if not actor is String or not _matches_version("transfer",key,actor,vote) or not vote.get("seq") is int or vote.seq < 1 or vote.seq > _facts.cursor().seq:
				return false
	for key in state.delegations:
		var row = state.delegations[key]
		if not key is String or not row is Dictionary or not row.get("actor") is String or not _matches_version("delegate",key,row.actor,row) or not row.get("scope") is Dictionary:
			return false
	_joint = saved.records.duplicate(true)
	_votes = state.votes.duplicate(true)
	_delegations = state.delegations.duplicate(true)
	expire(_facts.cursor().at)
	return true

# Equipment work and rescue each receive their own bound permission checks.
# Neither a clinical finding nor an order constitutes a motion decision.
func work_authority() -> Dictionary:
	return {"grant":_work_grant,"active":_work_active}

func _work_grant(proof: Dictionary, role: String) -> Dictionary:
	if role not in ["C1","C3"] or not _active.call() or not Data.plain(proof):
		return {}
	return _attending.call(proof,role)

func _work_active(actor: String, vote: Dictionary, plan: Dictionary, at: int) -> bool:
	if not Deadlines.through(at,vote.get("until",-1)) or _term_for.call(actor).get("term")!=vote.get("term"):
		return false
	var row: Dictionary = _facts.read(actor,["duties","body_limits"]).get("facts",{})
	if not row.has("duties") or not preload("../people/sensory_limits.gd").resolve(row).awake:
		return false
	for duty in row.duties:
		if duty.get("exclusive",false) and duty.get("id")!=plan.get("duty",""):
			return false
		if plan.method in duty.get("forbidden",[]):
			return false
	return true

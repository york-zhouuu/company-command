extends RefCounted
## D1 issues a non-transferable input at actor binding. No request may name its
## own signer or carry an "approved" boolean.
const Data = preload("../world/contract.gd")
const Track = preload("../world/trajectory.gd")
var _joint := {}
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

func bind_decisions(proof: Dictionary, role: String) -> Dictionary:
	if role not in ["C1","C3"] or not Data.plain(proof):
		return {}
	var grant: Dictionary = _attending.call(proof,role)
	if grant.is_empty():
		return {}
	var signer := {"actor":grant.actor,"term":grant.term,"until":grant.until,"role":role,"proof":proof.duplicate(true)}
	return {"transfer":_respond.bind(signer),"delegate":_delegate.bind(signer),"joint":_choose.bind(signer)}

func _current(signer: Dictionary) -> bool:
	if not _active.call() or signer.until <= _facts.cursor().at:
		return false
	var current: Dictionary = _attending.call(signer.proof,signer.role)
	return current.get("actor") == signer.actor and current.get("term") == signer.term

func _respond(slot: String, permit: String, holder: String, recipient: String, agree: bool, signer: Dictionary) -> String:
	var actor: String = signer.actor
	if not _current(signer) or not actor in [holder, recipient] or holder == recipient:
		return "not_authorized"
	var current: Dictionary = _facts.read(slot, ["reservation"])
	var grant: Dictionary = current.get("facts", {}).get("reservation", {})
	if grant.get("token") != permit or grant.holder != holder or grant.until < _facts.cursor().at:
		return "obsolete"
	var key := JSON.stringify([slot, permit, holder, recipient])
	if not _votes.has(key):
		_votes[key] = {}
	if agree:
		_votes[key][actor] = _facts.cursor().seq
	else:
		_votes[key].erase(actor)
	return "recorded"

func contribute(job: Dictionary, grant: Dictionary, point: Dictionary):
	var input: Dictionary = job.data
	var key := JSON.stringify([input.slot, grant.token, grant.holder, input.actor])
	var consent: Dictionary = _votes.get(key, {})
	if not grant.order.is_empty() or not grant.personal or grant.holder == input.actor:
		return null
	var proof = _facts.begin(job.id, input.slot, "transfer_consent", point)
	for actor in [grant.holder, input.actor]:
		if not consent.has(actor):
			return null
		var duty: Dictionary = proof.read(actor, ["duties"])
		if not duty.has("duties"):
			return null
		for promise in duty.duties:
			if promise.get("exclusive", false) or promise.get("resource") == input.slot:
				return null
		proof.cause(consent[actor])
	proof.require("D2")
	return proof

# Only an E1-bound decision owner receives this input. A proposal naming
# an actor cannot issue advance permission on the actor's behalf.
func _delegate(action: String, revision: int, limits: Dictionary, advance: Dictionary, until: int, signer: Dictionary) -> String:
	var actor: String = signer.actor
	if not _current(signer) or not _facts.read(actor, ["identity"]).has("facts") or action.is_empty():
		return "unavailable"
	var key := JSON.stringify([actor, action])
	if revision <= _delegations.get(key, {}).get("revision", -1):
		return "obsolete"
	if not Data.plain([limits, advance]):
		return "invalid_request"
	var scope := limits.duplicate(true)
	scope.erase("advance")
	if not advance.is_empty():
		if until < _facts.cursor().at or not advance.get("rooms") is Array or not advance.has("risk") or not advance.has("delay"):
			return "invalid_request"
		scope.advance = advance.duplicate(true)
		scope.advance.by_agent = true
	_delegations[key] = {"revision": revision, "until": until, "scope": scope}
	return "recorded"

func authorized_scope(actor: String, action: String, choice: Dictionary, through: int) -> Dictionary:
	var base: Dictionary = choice.get("scope", {}).duplicate(true)
	base.erase("advance")
	var record: Dictionary = _delegations.get(JSON.stringify([actor, action]), {})
	if record.is_empty() or through > record.until or record.revision != choice.get("delegation"):
		return base
	var selected: Dictionary = record.scope.duplicate(true)
	selected.erase("advance")
	return record.scope.duplicate(true) if selected == base else base

# One decision covers the entire submitted motion, not a single time slice.
# The queue adds origin after the actor chooses. That is the only excluded field.
static func _party(plan: Dictionary) -> Array:
	if not plan.get("actor") is String or not plan.get("choice") is Dictionary:
		return []
	# Only a separately authorized rescue can establish a passive patient.
	if plan.choice.has("passive") or plan.choice.has("suspended"):
		return []
	var partners = plan.choice.get("participants",[])
	var paths = plan.choice.get("together",{})
	if not partners is Array or not paths is Dictionary or partners.size() != paths.size():
		return []
	var actors := [plan.actor]
	for partner in partners:
		if not partner is String or partner.is_empty() or partner in actors or not paths.get(partner) is Array:
			return []
		if not Track.valid(paths[partner]):
			return []
		actors.append(partner)
	return actors

static func _valid_plan(plan: Dictionary, actor: String) -> bool:
	if plan.is_empty():
		return true
	var party := _party(plan)
	if party.size() < 2 or actor not in party or plan.has("origin"):
		return false
	if not plan.get("samples") is Array or not Track.valid(plan.samples):
		return false
	return plan.get("slot") is String and plan.get("token") is String and plan.get("enter") is bool and plan.get("target") is Dictionary and plan.get("pose") is String

func _choose(id: String, generation: int, revision: int, until: int, plan: Dictionary, signer: Dictionary) -> String:
	if not _current(signer) or not _facts.accepting_input():
		return "unavailable"
	if id.is_empty() or generation < 1 or revision < 0 or not Data.plain(plan) or not _valid_plan(plan,signer.actor):
		return "invalid_request"
	var key := JSON.stringify([id,generation,signer.actor])
	# Retain the revision of a withdrawn choice until its action is closed.
	# Late responses cannot reinstate the earlier plan.
	if revision <= _joint.get(key,{}).get("revision",-1):
		return "obsolete"
	# Appointments end at an exclusive boundary. E3 permits include their
	# last usable microsecond.
	until = mini(until,signer.until - 1)
	if not plan.is_empty() and until <= _facts.cursor().at:
		return "expired"
	# Persist the choice and its issuing term. Credentials never leave the port.
	_joint[key] = {"id":id,"generation":generation,"actor":signer.actor,"term":signer.term,
		"revision":revision,"until":until,"plan":plan.duplicate(true)}
	return "withdrawn" if plan.is_empty() else "recorded"

func joint_until(id: String, generation: int, task: Dictionary, limit: int) -> int:
	var party := _party(task)
	if party.is_empty():
		return -1
	if party.size() == 1:
		return limit
	var plan := task.duplicate()
	plan.erase("origin")
	for actor in party:
		var record: Dictionary = _joint.get(JSON.stringify([id,generation,actor]),{})
		if record.is_empty() or record.plan != plan or _term_for.call(actor).get("term") != record.term:
			return -1
		var body: Dictionary = _facts.read(actor,["identity","body_limits"]).get("facts",{})
		if not body.has("identity") or not preload("../people/sensory_limits.gd").resolve(body).awake:
			return -1
		limit = mini(limit,record.until)
	return limit

func release_motion(id: String, generation: int) -> void:
	for key in _joint.keys():
		if _joint[key].id == id and _joint[key].generation == generation:
			_joint.erase(key)

func capture() -> Dictionary:
	return {"votes":_votes.duplicate(true),"delegations":_delegations.duplicate(true),
		"joint":{"version":1,"records":_joint.duplicate(true)}}

func restore(state: Dictionary) -> bool:
	if not state.get("votes") is Dictionary or not state.get("delegations") is Dictionary:
		return false
	var saved = state.get("joint",{"version":1,"records":{}})
	if not saved is Dictionary or saved.get("version") != 1 or not saved.get("records") is Dictionary:
		return false
	for key in saved.records:
		var row = saved.records[key]
		if not row is Dictionary or not row.get("term") is int or row.term < 1 or not row.get("plan") is Dictionary:
			return false
		if not row.get("id") is String or row.id.is_empty() or not row.get("generation") is int or row.generation < 1:
			return false
		if not row.get("revision") is int or row.revision < 0 or not row.get("until") is int:
			return false
		if not row.get("actor") is String or row.actor.is_empty() or key != JSON.stringify([row.id,row.generation,row.actor]):
			return false
		if not _valid_plan(row.plan,row.actor):
			return false
	_joint = saved.records.duplicate(true)
	_votes = state.votes.duplicate(true)
	_delegations = state.delegations.duplicate(true)
	return true

# Rescue grants are separate from a signed motion. No transport permission
# is inferred from a clinical finding, an order, or the patient's silence.
func rescue_authority() -> Dictionary:
	return {"grant":_rescue_grant,"active":_rescue_active}

func _rescue_grant(proof: Dictionary, role: String) -> Dictionary:
	if role not in ["C1","C3"] or not _active.call() or not Data.plain(proof):
		return {}
	return _attending.call(proof,role)

func _rescue_active(actor: String, vote: Dictionary, plan: Dictionary, at: int) -> bool:
	if vote.get("until",-1)<at or _term_for.call(actor).get("term")!=vote.get("term"):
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

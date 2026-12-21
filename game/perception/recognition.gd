extends RefCounted
## P11. Match only the exact display and operation. No other perception stream
## advances when the operator acknowledges one of these receipts.
var pending := {}
var ready := {}

func register(ticket: Dictionary) -> void:
	pending[ticket.id] = ticket.duplicate(true)

func noticed(actor: String, decision: Dictionary) -> void:
	for marker in decision.get("contacts", []):
		var ticket: Dictionary = pending.get(marker.token,{})
		if ticket.get("actor") != actor or ticket.effect != marker.effect:
			continue
		if decision.material.to < ticket.from or decision.material.from > ticket.to:
			continue
		ready[ticket.id] = {"link":decision.link,"id":ticket.id,"span":ticket.span.duplicate(true),
			"at":decision.material.available,"precision":marker.precision}

func settle(actor: String, through: Dictionary, retired := false) -> void:
	for token in pending:
		var t: Dictionary = pending[token]
		if t.actor == actor and (retired or through.at >= t.to and through.seq >= t.effect[0]) and not ready.has(token):
			ready[token] = {"id":token,"at":through.at,"span":{}}

func take(ticket: Dictionary) -> Dictionary:
	if pending.get(ticket.id) != ticket:
		return {}
	return ready.get(ticket.id,{}).duplicate(true)

func confirm(ticket: Dictionary) -> void:
	if pending.get(ticket.id) == ticket and ready.has(ticket.id):
		ready.erase(ticket.id)
		pending.erase(ticket.id)

func capture() -> Dictionary:
	return {"pending":pending,"ready":ready}

func restore(state: Dictionary, actions: Dictionary) -> bool:
	if state.get("pending") != actions or not state.get("ready") is Dictionary:
		return false
	pending = state.pending
	ready = state.ready
	for id in ready:
		var result = ready[id]
		var ticket = pending.get(id)
		if not ticket is Dictionary or ticket.get("id") != id or not result is Dictionary or result.get("id") != id:
			return false
		if not result.get("span") is Dictionary or not result.get("at") is int:
			return false
		if not result.span.is_empty() and (result.span != ticket.get("span") or not result.has("link")):
			return false
	return true

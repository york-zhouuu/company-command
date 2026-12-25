extends RefCounted
## X3 acquires a proof for exactly one synchronous use. Hardware callbacks
## carry no capability to fetch another packet, even for the same person.
const Id = preload("../runtime/vault.gd")
var _entry: WeakRef
var _proof := {}
var _granted := {}
var _output := {}

func _init(entry) -> void:
	_entry = weakref(entry)

func authorize(proof: Dictionary) -> Dictionary:
	if _proof.is_empty() or proof!=_proof: return {}
	return _granted.duplicate(true)

func _open(key: String, grant: Dictionary):
	var entry = _entry.get_ref()
	if not _proof.is_empty() or not entry.authorized(): return null
	var issue: Callable = entry.take(key)
	if not issue.is_valid(): return null
	_proof = {"id":Id.identity()}
	_granted = grant
	_granted.run = entry.run
	var port = issue.call(_proof.duplicate(),1)
	if port==null: _close()
	return port

func _close() -> void:
	_proof = {}
	_granted = {}

func memory(job: Dictionary, op: String, args := {}) -> Dictionary:
	var q: Dictionary = job.q
	var port = _open("B3.memory",{"observer":q.actor,"term":q.term,"post":q.post,"purpose":q.purpose,
		"work":q.work,"package":q.package,"generation":q.generation,"until":job.grant.until,
		"requester":job.owner,"uses":[op],"operation":q.get("operation",""),"permissions":[]})
	if port==null: return {}
	var data: Dictionary = args.duplicate(true)
	data.merge({"package":q.package,"id":Id.identity(),"operation":q.get("operation",""),"claim":job.get("claim","")})
	var reply: Dictionary = port.request(op,data)
	_close()
	return reply

func view(job: Dictionary, use: String) -> Dictionary:
	var state := memory(job,"recheck")
	if state.get("status")!="current" or state.get("version")!=job.q.version: return {}
	var scope := memory(job,"material_scope")
	if scope.get("status")!="current" or not scope.local or scope.version!=job.q.version: return {}
	if job.has("claim") and (scope.get("claim")!=job.claim or scope.get("phase")!="claimed"): return {}
	if job.has("scope") and scope!=job.scope: return {}
	if use=="recheck" or job.q.has("request_digest"): return scope
	var packet := memory(job,"context")
	if packet.get("complete")!=true or packet.get("more")!=[] or not packet.get("items") is Array or not packet.get("text") is String: return {}
	if packet.get("status")!="ok" or packet.get("package")!=job.q.package or packet.get("version")!=job.q.version: return {}
	if packet.items.map(func(item): return item.id)!=scope.refs: return {}
	job.scope = scope
	packet.until = scope.until
	if use=="dispatch" and (not job.has("input") or job.input.attempt!=job.attempt):
		var registered := memory(job,"register_input",{"attempt":job.attempt})
		if registered.get("status")!="registered": return {}
		job.input = {"actor":job.q.actor,"package":job.q.package,"version":job.q.version,"claim":job.get("claim",""),
			"attempt":job.attempt,"proof":registered.proof,"run":job.run,"branch":job.branch,
			"operation":job.q.get("operation",""),"generation":job.q.generation}
		job.get_or_add("registered",{})[job.attempt] = job.input.duplicate()
	return packet

func device(guard: Dictionary, action: String, args := {}) -> Dictionary:
	var port = _open("B1.message",{"observer":guard.actor,"term":guard.term,"until":guard.until,
		"uses":["process","result","cancel"],"evidence":guard})
	if port==null: return {}
	var response := {}
	match action:
		"take":
			var start: Dictionary = port.progress("process")
			if start.get("status")=="ok":
				var offered: Dictionary = port.take("process",start.cursor,_entry.get_ref()._work.now,1)
				if offered.get("status")=="ok" and offered.items.size()==1 and offered.items[0].data.get("request")==guard.process:
					response = {"cursor":start.cursor,"next":offered.next,"page":offered.items[0].data}
					# Receipt is confirmed by the caller before this single-use grant is dropped.
					response.port = port
					return response
		"current":
			# Issuing the grant checks the current released reference and device.
			response = {"status":"current"}
		_:
			response = port.request(action,args)
	_close()
	return response

func confirm(page: Dictionary) -> bool:
	var answer: Dictionary = page.port.confirm("process",page.cursor,page.next)
	_close()
	return answer.get("status")=="accepted"

static func covered_refs(job: Dictionary, event: Dictionary):
	var offsets = event.get("covered",[])
	if not offsets is Array: return null
	var refs := []
	for n in offsets:
		if not job.has("scope") or not n is float and not n is int or int(n)!=n or n<0 or n>=job.scope.refs.size(): return null
		refs.append(job.scope.refs[int(n)])
	return refs

func record(job: Dictionary, event: Dictionary, evidence: Dictionary) -> bool:
	var refs = []
	if evidence.input_status=="proved":
		refs = covered_refs(job,event)
		if refs==null: return false
		if event.get("full",false): job.full = true
	evidence.refs = refs
	if not job.has("input"): return job.get("purpose")=="process" or evidence.input_status!="proved"
	var data: Dictionary = job.input.duplicate()
	data.merge({"segment":evidence.segment,"offset":evidence.get("offset",0),"count":evidence.get("count",0),
		"refs":refs,"state":evidence.input_status})
	var reply: Dictionary = _entry.get_ref().take("B3.input_evidence",[data])
	if reply.get("status")!="registered": return false
	if reply.receipt!="":
		job.input_receipt = reply.receipt
		evidence.input_receipt = reply.receipt
	return true

func used(job: Dictionary) -> bool:
	if not job.get("full",false): return false
	if job.get("purpose")=="process" or job.scope.refs.is_empty(): return true
	var reply := memory(job,"used",{"outcome":"input","attempt":job.attempt,"refs":job.scope.refs})
	return reply.get("status")=="accepted" and reply.receipt==job.get("input_receipt")

func verify(guard: Dictionary, args: Dictionary) -> bool:
	return not _output.is_empty() and _output.guard==guard and _output.result==args

# Only at the results barrier, for an unrecoverable old claim. No new grant.
func finish_prior(job: Dictionary) -> void:
	var entry=_entry.get_ref()
	var q: Dictionary=job.q
	if job.purpose=="process":
		entry.take("B1.finish_processing",[q.operation,job.cursor,job.identity])
		return
	var closed: Dictionary=entry.take("B3.finish_processing",[{"actor":q.actor,"operation":q.operation,
		"claim":job.claim,"package":q.package,"reason":"expired","prior_run":job.claim_run}])
	job.conclusion=closed.get("status","")

func finish(job: Dictionary, result: Dictionary) -> bool:
	var parsed = result.get("parsed")
	var valid := result.get("status")=="complete" and parsed is Dictionary and parsed.size()==1 and job.get("full",false)==true
	if job.purpose=="organize":
		if valid and parsed.get("order") is Array and job.has("input_receipt"):
			var outcome := memory(job,"result",{"attempt":job.attempt,"receipt":job.input_receipt,"order":parsed.order})
			if outcome.get("status")=="adopted":
				job.conclusion = "adopted"
				job.order_digest = JSON.stringify(parsed.order).sha256_text()
				return true
		var closed: Dictionary = _entry.get_ref().take("B3.finish_processing",[{"actor":job.q.actor,"package":job.q.package,"claim":job.claim,"operation":job.q.operation,"reason":result.get("reason","invalid_order_or_receipt")}])
		job.conclusion = closed.get("status","")
		return false
	var guard: Dictionary = job.q.guard
	var args := {"request":guard.process,"generation_key":guard.generation}
	if valid and parsed.get("text") is String and not parsed.text.strip_edges().is_empty():
		var source: String = job.q.source
		if source==parsed.text:
			args.merge({"receipt":Id.identity(),"version":guard.version,"part":guard.part,"range":"whole_received_unit",
				"gaps":[],"text":parsed.text,"attempt":job.attempt})
			_output = {"guard":guard,"result":args}
			var outcome := device(guard,"result",args)
			_output = {}
			if outcome.get("status")=="accepted":
				job.output_ref = args.receipt
				return true
	var cancelled := device(guard,"cancel",{"request":guard.process,"generation_key":guard.generation})
	if cancelled.get("status")!="cancelled" and job.has("cursor"):
		_entry.get_ref().take("B1.finish_processing",[guard.process,job.cursor,job.identity])
	return false

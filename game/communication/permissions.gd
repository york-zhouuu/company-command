extends RefCounted
## B1 issues a purpose-bound capability to trusted owners only. The proof
## remains in the caller's process, not in a message or a checkpoint.
const USES := {
	"D1":["submit","retry","withdraw","delivery","returned"],
	"D3":["submit","retry","withdraw","delivery","returned"],
	"D5":["submit","retry","withdraw","delivery","returned","sample"],
	"B3":["notice","inspect","open","resume","stop","portions","reference","withdrawals","process"],
	"C2":["appoint","rebind","deposit"],"E1":["subscribe","revoke"],
	"X3":["process","result","cancel"]}
var _service: WeakRef
var _issuers: Dictionary
var _live := true
var _book = preload("../runtime/credentials.gd").new()

func _init(service, issuers: Dictionary) -> void:
	_service = weakref(service)
	_issuers = issuers

func authorized(role: String) -> bool:
	return _issuers.has(role) and _issuers[role].is_valid()

func for_owner(role: String) -> Callable:
	if not USES.has(role) and not role in ["C1","C3"]:
		return Callable()
	return issue.bind(role)

func scope(proof: Dictionary, role: String) -> Dictionary:
	if not _live or not _issuers.has(role):
		return {}
	var issuer: Callable = _issuers[role]
	if not issuer.is_valid():
		return {}
	var result = issuer.call(proof.duplicate(true))
	if not result is Dictionary:
		return {}
	var actor: String = result.get("observer","")
	var service = _service.get_ref()
	if service == null or actor.is_empty() or result.get("run") != service.facts.cursor().run:
		return {}
	var term: Dictionary = service.term_for(actor)
	if term.is_empty() or term.term != result.get("term",term.term):
		return {}
	if role=="X3" and not service.reading.approved(actor,term.term,result.get("evidence",{})): return {}
	var use := "D1" if role in ["C1","C3"] else role
	return {"role":use,"owner":role,"actor":actor,"term":term.term,
		"until":mini(result.get("until",9223372036854775807),term.get("until",9223372036854775807)),
		"evidence":result.get("evidence",{}).duplicate(true),"post":result.get("post",""),
		"uses":result.get("uses",USES[use]).duplicate(),"run":service.facts.cursor().run}

func issue(proof: Dictionary, version: int, role: String):
	var approved := scope(proof,role)
	if approved.is_empty(): return null
	var replace := [approved.post,approved.uses]
	if role=="X3": replace.append_array([approved.evidence.process,approved.evidence.item,approved.evidence.epoch,approved.evidence.generation])
	var grant = _book.issue("B1",role,version,approved,replace,scope.bind(proof.duplicate(true),role))
	return Port.new(self,grant) if grant != null else null

func close() -> void:
	_live = false
	_book.close()

class Port:
	var _access: WeakRef
	var _grant
	var _scope: Dictionary
	var _token: String

	func _init(access, grant) -> void:
		_access = weakref(access)
		_grant = grant
		_scope = grant.scope
		_token = grant.token

	func request(op: String, args: Dictionary = {}) -> Dictionary:
		var access = _access.get_ref()
		if access == null or not _grant.current():
			return {"status":"obsolete"}
		if not op in USES[_scope.role] or not op in _scope.uses or not preload("../world/contract.gd").plain(args):
			return {"status":"forbidden"}
		# Formal editions are published through D5 with the sender and receiver
		# checks attached. This port still serves progress and transport receipts.
		if _scope.role=="D5" and op=="submit" and args.get("kind")!="progress":
			return {"status":"forbidden"}
		var service = access._service.get_ref()
		return service.request(_scope,op,args.duplicate(true),_token).duplicate(true)

	func progress(use: String) -> Dictionary:
		return request(use,{"page":"progress"})
	func take(use: String, cursor: String, through: int, limit: int) -> Dictionary:
		return request(use,{"page":"take","cursor":cursor,"through":through,"limit":limit})
	func confirm(use: String, cursor: String, next: String) -> Dictionary:
		return request(use,{"page":"confirm","cursor":cursor,"next":next})

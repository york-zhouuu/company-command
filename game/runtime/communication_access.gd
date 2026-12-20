extends RefCounted
## E1 issues a purpose-bound capability to trusted owners only. The proof
## remains in the caller's process, not in a message or a checkpoint.
const USES := {
	"D1":["submit","retry","withdraw","delivery","returned","delegate"],
	"D3":["submit","retry","withdraw","delivery","returned"],
	"D5":["submit","retry","withdraw","delivery","returned","sample"],
	"B3":["notice","inspect","open","resume","stop","portions","reference","withdrawals","process"],
	"B4":["reports"],"C2":["appoint","rebind","deposit"],"E1":["subscribe","revoke"],
	"X3":["process","result","cancel"],"E5":["sample"]}
var _service: WeakRef
var _issuers: Dictionary
var _live := true
var _keys := {}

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
	if service == null or actor.is_empty():
		return {}
	var term: Dictionary = service.term_for(actor)
	if term.is_empty() or term.term != result.get("term",term.term):
		return {}
	var use := "D1" if role in ["C1","C3"] else role
	return {"role":use,"owner":role,"actor":actor,"term":term.term,
		"until":mini(result.get("until",9223372036854775807),term.get("until",9223372036854775807)),
		"evidence":result.get("evidence",{}).duplicate(true),"post":result.get("post",""),
		"uses":result.get("uses",USES[use]).duplicate(),"run":service.facts.cursor().run}

func issue(proof: Dictionary, version: int, role: String):
	if version != 1 or not _live:
		return null
	var grant := scope(proof,role)
	if grant.is_empty():
		return null
	var key := JSON.stringify([role,grant.actor,grant.term,grant.post,grant.uses])
	var token: String = preload("vault.gd").identity()
	_keys[key] = token
	return Port.new(self,proof.duplicate(true),grant,key,token)

func close() -> void:
	_live = false
	_keys.clear()

class Port:
	var _access: WeakRef
	var _proof: Dictionary
	var _scope: Dictionary
	var _key: String
	var _token: String

	func _init(access, proof: Dictionary, grant: Dictionary, key: String, token: String) -> void:
		_access = weakref(access)
		_proof = proof
		_scope = grant
		_key = key
		_token = token

	func request(op: String, args: Dictionary = {}) -> Dictionary:
		var access = _access.get_ref()
		if access == null or access._keys.get(_key) != _token or access.scope(_proof,_scope.owner) != _scope:
			return {"status":"obsolete"}
		if not op in USES[_scope.role] or not op in _scope.uses or not preload("../world/contract.gd").plain(args):
			return {"status":"forbidden"}
		var service = access._service.get_ref()
		return service.request(_scope,op,args.duplicate(true),_token).duplicate(true)

	func progress(use: String) -> Dictionary:
		return request(use,{"page":"progress"})
	func take(use: String, cursor: String, through: int, limit: int) -> Dictionary:
		return request(use,{"page":"take","cursor":cursor,"through":through,"limit":limit})
	func confirm(use: String, cursor: String, next: String) -> Dictionary:
		return request(use,{"page":"confirm","cursor":cursor,"next":next})

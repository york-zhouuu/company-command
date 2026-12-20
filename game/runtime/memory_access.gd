extends RefCounted
## E1 grants identify a deployment and a particular use. No world authority.
const Vault = preload("vault.gd")
const Data = preload("../world/contract.gd")
const ACTOR := ["material","expand","context","space","changes","recall","read","progress","cancel","interpret","used","recheck","maintain","release","note","bookmark","excerpt","reopen","attach","detach","organize"]
const USES := {"C1":ACTOR,"C3":ACTOR,"C4":["material","space","recheck","context","changes","used"],
	"B4":["briefing"],"X3":["organize","context","recheck","used","result","cancel"],
	"D1":["handled","feedback"],"D2":["basis"],"C5":["understood"],"C2":["publish","withdraw"],"D4":["settle"]}
var _approvals: Dictionary
var _session: WeakRef
var _keys := {}
var _run: String

func _init(owner, run: String, approvals: Dictionary) -> void:
	_approvals = approvals
	_session = weakref(owner)
	_run = run

func for_owner(role: String) -> Callable:
	if not USES.has(role) or not _approvals.has(role) or not _approvals[role].is_valid():
		return Callable()
	return issue.bind(role)

func _resolve(role: String, proof: Dictionary) -> Dictionary:
	var owner = _session.get_ref()
	if owner == null or _run.is_empty() or not _approvals[role].is_valid():
		return {}
	var p = _approvals[role].call(proof.duplicate(true))
	if not p is Dictionary or not p.get("observer") is String:
		return {}
	var grant: Dictionary = owner.grant(p.observer)
	if grant.is_empty() or p.get("term",grant.term) != grant.term:
		return {}
	var post: String = p.get("post","")
	if post != "" and post not in grant.posts:
		return {}
	if role == "B4" and (post.is_empty() or post not in grant.command):
		return {}
	var scope := {"actor":p.observer,"role":role,"term":grant.term,"post":post,"run":_run,
		"purpose":p.get("purpose",role),"until":mini(p.get("until",grant.until),grant.until),
		"uses":p.get("uses",USES[role]).duplicate(),"work":p.get("work",""),
		"package":p.get("package",""),"permissions":p.get("permissions",[]).duplicate(),
		"generation":p.get("generation",1)}
	if scope.until <= owner.time() or not Data.plain(scope):
		return {}
	return scope

func issue(proof: Dictionary, version: int, role: String):
	if version != 1:
		return null
	var scope := _resolve(role,proof)
	if scope.is_empty():
		return null
	var key := JSON.stringify([role,scope.actor,scope.term,scope.post,scope.purpose,scope.work,scope.package])
	var token := Vault.identity()
	_keys[key] = token
	return Port.new(self,scope,proof.duplicate(true),key,token)

func close() -> void:
	_run = ""
	_keys.clear()
	_approvals.clear()

class Port:
	var _access: WeakRef
	var _scope: Dictionary
	var _proof: Dictionary
	var _key: String
	var _token: String

	func _init(access, scope: Dictionary, proof: Dictionary, key: String, token: String) -> void:
		_access = weakref(access)
		_scope = scope
		_proof = proof
		_key = key
		_token = token

	func request(op: String, args: Dictionary = {}) -> Dictionary:
		var access = _access.get_ref()
		if access == null or access._keys.get(_key) != _token or access._resolve(_scope.role,_proof) != _scope:
			return {"status":"obsolete"}
		if op not in USES[_scope.role] or op not in _scope.uses or not Data.plain(args):
			return {"status":"forbidden"}
		for field in ["work","package"]:
			if _scope[field] != "" and args.get(field,_scope[field]) != _scope[field]:
				return {"status":"unavailable"}
		return access._session.get_ref().request(_scope,op,args.duplicate(true),_token).duplicate(true)

	func progress(use: String, work := "") -> Dictionary:
		return request(use,{"page":"progress","work":work})

	func take(use: String, cursor: String, through: int, limit: int, work := "") -> Dictionary:
		return request(use,{"page":"take","work":work,"cursor":cursor,"through":through,"limit":limit})

	func confirm(use: String, cursor: String, next: String, work := "") -> Dictionary:
		return request(use,{"page":"confirm","work":work,"cursor":cursor,"next":next})

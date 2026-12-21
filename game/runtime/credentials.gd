extends RefCounted
## Each issuer owns a book. Only the original issuer can narrow or renew a scope.
const Vault = preload("vault.gd")
var _active := {}

func issue(provider: String, owner: String, version: int, scope: Dictionary, replacement: Array, renew: Callable):
	if version != 1 or scope.is_empty() or scope.get("run","") == "":
		return null
	var key := JSON.stringify([scope.run,provider,owner,scope.actor,scope.term,version,replacement])
	var grant := Grant.new()
	grant.book = weakref(self)
	grant.scope = scope.duplicate(true)
	grant.renew = renew
	grant.key = key
	grant.token = Vault.identity()
	_active[key] = grant.token
	return grant

func revoke(grant) -> void:
	if _active.get(grant.key) == grant.token:
		_active.erase(grant.key)

func close() -> void:
	_active.clear()

class Grant:
	var book: WeakRef
	var key: String
	var token: String
	var scope: Dictionary
	var renew: Callable

	func current() -> bool:
		var issuer = book.get_ref()
		return issuer != null and issuer._active.get(key) == token and renew.is_valid() and renew.call() == scope

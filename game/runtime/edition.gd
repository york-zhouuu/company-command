extends RefCounted
## One producer, one authorized purpose. References are local to this grant.
const Vault = preload("vault.gd")
var scope := {}
var rows := {}
var refs := {}
var adopted := {}
var version := 0
var ack := 0
var nonce := ""

func publish(grant: Dictionary, values: Dictionary) -> void:
	if grant!=scope:
		scope = grant.duplicate(true)
		refs.clear()
		rows.clear()
		nonce = Vault.identity()
		version += 1
	var next := {}
	for id in refs.keys():
		if not values.has(id): refs.erase(id)
	for id in values:
		if not refs.has(id): refs[id] = Vault.identity()
		next[refs[id]] = values[id]
	if rows!=next:
		rows = next.duplicate(true)
		nonce = Vault.identity()
		version += 1

func pull(base: int, offset: int, limit: int, ticket: String) -> Dictionary:
	if offset<0 or limit<=0 or (offset!=0 and ticket!=nonce):
		return {"status":"refresh"}
	var reset := base!=ack or base==0
	var changes := []
	if not reset:
		for ref in adopted:
			if not rows.has(ref): changes.append({"ref":ref,"withdraw":true})
	for ref in rows:
		if reset or rows[ref]!=adopted.get(ref):
			changes.append({"ref":ref,"value":rows[ref]})
	var end := mini(offset+limit,changes.size())
	return {"status":"ok","format":2,"version":version,"reset":reset,"ticket":nonce,
		"changes":changes.slice(offset,end,1,true),"next":end,"complete":end==changes.size()}

func confirm(ticket: String, received: int) -> bool:
	if nonce!=ticket or version!=received: return false
	ack = received
	adopted = rows.duplicate(true)
	return true

func port() -> Dictionary:
	return {"pull":pull,"confirm":confirm}

func capture() -> Dictionary:
	return {"scope":scope,"refs":refs,"rows":rows,"adopted":adopted,"version":version,"ack":ack}

func restore(data: Dictionary) -> bool:
	for key in ["scope","refs","rows","adopted"]:
		if not data.get(key) is Dictionary: return false
	if not data.get("version") is int or not data.get("ack") is int or data.ack>data.version:
		return false
	for ref in data.refs.values():
		if not data.rows.has(ref): return false
	scope = data.scope
	refs = data.refs
	rows = data.rows
	adopted = data.adopted
	version = data.version
	ack = data.ack
	nonce = Vault.identity()
	return true

static func receipt(state: Dictionary) -> Dictionary:
	return {"confirmed":state.ack,"pending":state.version,"rows":state.adopted,"scope":state.scope}

extends RefCounted
## D2 operates on one closed set. Existing possession is never voted away.
## Only the additional shares and explicitly allowed choices compete.
var held := {}
var options := {}
var edges := {}
var blocked := {}
var _seen := {}

static func collect(keys: Array) -> Dictionary:
	var seen := {}
	var totals := {}
	for key in keys:
		var spec: Dictionary = key if key is Dictionary else {"key":key}
		var tag := JSON.stringify(spec.key)
		var source := JSON.stringify([tag,spec.get("source",spec.key),spec.get("use","")])
		var part := {"size":spec.get("size",1),"capacity":spec.get("capacity",1)}
		if spec.has("group"): part.group = spec.group
		if seen.has(source):
			if seen[source]!=part: totals[tag].capacity = 0
			continue
		seen[source] = part
		if not totals.has(tag): totals[tag] = part.duplicate()
		else:
			var prior: Dictionary = totals[tag]
			prior.size += part.size
			prior.capacity = mini(prior.capacity,part.capacity) if prior.get("group")==part.get("group") else 0
	return totals

static func combinations(units: Dictionary, previous: Dictionary, rule: Dictionary, parts: Callable, cut: Dictionary) -> Array:
	var possibilities := [{"units":units.duplicate(true),"hands":{}}]
	for tag in units:
		if units[tag].has("uses"): continue
		var key: Array = JSON.parse_string(tag)
		if key.size()!=2 or key[0] in ["reservation","device","place","station","drive","edge","part","vehicle"]: continue
		if key[0]==rule.get("passive"): continue
		var choices: Dictionary = rule.get("people",{}).get(key[0],{})
		var permissions: Array = choices.get("parts",{}).get(key[1],[])
		var required: bool = key[1] in choices.get("required",[])
		var result: Dictionary = parts.call(key[0],key[1],cut,permissions,required)
		if result.status in ["absent","unmapped"] and not required: continue
		if result.status!="ok": return []
		var allowed: Array = result.choices.duplicate()
		if allowed==[[]]: continue
		var current: Array = previous.get("hands",{}).get(tag,[])
		if not current.is_empty():
			if current in allowed:
				allowed.erase(current)
				allowed.push_front(current)
			if not choices.get("switch",false):
				if current not in allowed: return []
				allowed = [current]
		var expanded := []
		for choice in possibilities:
			for assignment in allowed:
				var next: Dictionary = choice.duplicate(true)
				var fits := true
				for zone in assignment:
					var limb := JSON.stringify(["part",key[0],zone])
					if next.units.has(limb):
						fits = false
						break
					next.units[limb] = {"capacity":1,"size":1}
				if not fits: continue
				# Actual anatomy replaces the exclusive name for arbitration.
				if key[1]!="move": next.units.erase(tag)
				next.hands[tag] = assignment.duplicate()
				expanded.append(next)
		possibilities = expanded
	return possibilities

# [from,to) except a point claim, which occupies that exact microsecond.
# Old support remains in the set until actual surrender. During renewal
# overlapping portions for one holder count once, at the tighter limit.
static func span_of(window: Dictionary) -> Array:
	if window.is_empty(): return [0,9223372036854775807]
	return [window.from,maxi(window.from+1,window.to)]

static func account(ledger: Dictionary, tag: String, owner: String, use: Dictionary, period: Array) -> bool:
	if use.size<=0 or use.size>use.capacity: return false
	var entries: Array = ledger.get(tag,[]).duplicate()
	if use.has("uses"):
		for claim in use.uses:
			entries.append([JSON.stringify([owner,claim[0]]),use,[claim[1],claim[2]]])
	else: entries.append([owner,use,period])
	var edges_at := {}
	for entry in entries:
		edges_at[entry[2][0]] = true
	for at in edges_at:
		var active := {}
		var capacity := 9223372036854775807
		var group
		for entry in entries:
			if at<entry[2][0] or at>=entry[2][1]: continue
			var term: Dictionary = entry[1]
			if not active.is_empty() and group!=term.get("group"): return false
			group = term.get("group")
			active[entry[0]] = maxi(active.get(entry[0],0),term.size)
			capacity = mini(capacity,term.capacity)
		for n in active.values(): capacity -= n
		if capacity<0: return false
	ledger[tag] = entries
	return true

func _fit(ids: Array, index: int, totals: Dictionary, answer: Dictionary) -> bool:
	if index>=ids.size(): return true
	var id: String = ids[index]
	for other in edges.get(id,{}):
		if answer.has(other): return false
	for choice in options[id]:
		var next: Dictionary = totals.duplicate()
		var possible := true
		for tag in choice.units:
			var part: Dictionary = choice.units[tag]
			if not account(next,tag,id,part,choice.period):
				possible = false
				break
		if not possible: continue
		answer[id] = choice
		if _fit(ids,index+1,next,answer): return true
		answer.erase(id)
	return false

func _minimal(ids: Array, base: Dictionary) -> void:
	if ids.is_empty() or ids.all(func(id):return blocked.has(id)): return
	var key := JSON.stringify(ids)
	if _seen.has(key): return
	_seen[key] = true
	if _fit(ids,0,base,{}): return
	var conflict := ids.duplicate()
	for id in ids:
		var reduced := conflict.duplicate()
		reduced.erase(id)
		if not _fit(reduced,0,base,{}): conflict = reduced
	for id in conflict: blocked[id] = true
	# Every other minimal obstruction omits at least one of these claims.
	for id in conflict:
		var remaining := ids.duplicate()
		remaining.erase(id)
		_minimal(remaining,base)

func select() -> Dictionary:
	var base := {}
	for handle in held:
		var lease: Dictionary = held[handle]
		for tag in lease.units:
			if not account(base,tag,handle,lease.units[tag],span_of(lease.window)): return {}
	var owners := {}
	var adjacent := edges.duplicate(true)
	for id in options:
		for choice in options[id]:
			for tag in choice.units:
				var other: String = owners.get(tag,id)
				if other!=id:
					adjacent.get_or_add(id,{})[other] = true
					adjacent.get_or_add(other,{})[id] = true
				else: owners[tag] = id
	var unseen := options.duplicate()
	var result := {}
	while not unseen.is_empty():
		var ids := []
		var work := [unseen.keys().front()]
		while not work.is_empty():
			var id: String = work.pop_back()
			if not unseen.erase(id): continue
			ids.append(id)
			work.append_array(adjacent.get(id,{}).keys())
		ids.sort()
		_minimal(ids,base)
		_fit(ids.filter(func(k):return not blocked.has(k)),0,base,result)
	return result

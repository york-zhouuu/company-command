extends RefCounted
## Dispatch estimates are private to X3. Only actual owner deadlines can expire work.
const Deadlines = preload("../core/deadlines.gd")
var _limits: Dictionary
var _models: Dictionary
var _side := {}
var _actor := {}
var _recent := {}
var _last_kind := ""
var _turn := 0
var refused := []

func _init(bundle: Dictionary) -> void:
	_limits = bundle.limits
	_models = bundle.models

func _service(book: Dictionary, key: String, now: int) -> float:
	if not book.has(key): return 0.0
	var item: Dictionary = book[key]
	return item.cost * pow(0.5,float(maxi(0,now-item.at))/float(_limits.decay_us))

func _charge(book: Dictionary, key: String, now: int, share: float) -> void:
	book[key] = {"cost":_service(book,key,now)+share,"at":now}

func _bucket(kind: String, size: int, count: int, continued: bool) -> String:
	return JSON.stringify([kind,nearest_po2(maxi(size,1)),count,continued])

func account(batch: Dictionary, elapsed: int, now: int) -> void:
	var share := float(elapsed)/batch.charges.size()
	var width := 0
	for item in batch.charges:
		_charge(_actor,item.actor,now,share)
		_charge(_side,item.side,now,share)
		width = maxi(width,item.bytes)
	var key := _bucket(batch.model,width,batch.charges.size(),batch.charges[0].continued)
	_recent[key] = maxi(elapsed,ceili(float(_recent.get(key,0))*0.9))
	_last_kind = batch.model
	_turn += 1

static func deadline(job: Dictionary) -> Dictionary:
	var business: Dictionary = job.q.deadline
	if business.is_empty() or job.until <= business.at:
		return {"at":job.until,"inclusive":false}
	return business

func _cost(kind: String, size: int, rows: int, continued: bool) -> int:
	var bound := int(_limits[kind+"_row_us"]) * rows
	return maxi(bound,int(_recent.get(_bucket(kind,size,rows,continued),0)))

func _rank(job: Dictionary, now: int) -> Dictionary:
	var end := deadline(job)
	var duration := _cost(job.kind,job.bytes,1,job.segment > 0)
	var left := 1
	if job.kind == "plan":
		var input := mini(int(_models.plan.context),job.bytes)
		var prefill := ceili(float(input)/float(_limits.prefill))
		left = maxi(1,prefill + int(_models.plan.output) - job.segment)
	var total := duration * left
	var possible: bool = Deadlines.through(now+total,end.at) if end.inclusive else Deadlines.before(now+total,end.at)
	var slack: int = end.at - now - total
	var urgent: bool = possible and (slack < _limits.segment_us or (not end.inclusive and slack == _limits.segment_us))
	return {"job":job,"duration":duration,"slack":slack,"inclusive":end.inclusive,"possible":possible,"urgent":urgent,
		"side":_service(_side,job.grant.side,now),"actor":_service(_actor,job.q.actor,now)}

static func _less(a: Dictionary, b: Dictionary) -> bool:
	if a.urgent != b.urgent: return a.urgent
	if a.possible != b.possible: return a.possible
	if a.possible and a.slack != b.slack: return a.slack < b.slack
	if a.side != b.side: return a.side < b.side
	if a.actor != b.actor: return a.actor < b.actor
	return a.job.order < b.job.order

static func _fits(others: Array, cost: int, selected: Array) -> bool:
	for other in others:
		if not other.possible: continue
		var wait := cost
		if other.job.key in selected: wait -= other.duration
		if wait > other.slack or (wait == other.slack and not other.inclusive): return false
	return true

func select(work, now: int, spare: int) -> Array:
	refused.clear()
	var rows := []
	var held := 0
	for key in work.current.values():
		var job: Dictionary = work.jobs[key]
		if job.kind == "plan" and (job.state == "inflight" or (job.state == "queued" and job.segment > 0)): held += 1
		if job.state == "queued":
			var rank := _rank(job,now)
			if rank.duration > _limits.segment_us: refused.append(key)
			else: rows.append(rank)
	if rows.any(func(row): return not row.job.has("purpose")):
		rows = rows.filter(func(row): return not row.job.has("purpose"))
	if held >= _models.plan.batch:
		rows = rows.filter(func(r): return r.job.kind != "plan" or r.job.segment > 0)
	if rows.is_empty(): return []
	rows.sort_custom(_less)
	var first: Dictionary = rows[0]
	if not first.urgent and _turn > 0:
		for other in rows:
			if other.job.kind == _last_kind: continue
			if _fits(rows,other.duration,[other.job.key]):
				first = other
				break
	var job: Dictionary = first.job
	var chosen := [job.key]
	var bytes: int = job.bytes
	var width := bytes
	# The worker makes the exact decision after tokenization. A causal row
	# cannot exceed the context ceiling. Reserve space before adding any row.
	var quick_room := spare + int(_limits.quick_space)
	var tokens := mini(width+512,int(_models.choose.context))
	if job.kind == "plan" and job.segment == 0: held += 1
	for row in rows:
		if chosen.size() >= _models[job.kind].batch: break
		var candidate: Dictionary = row.job
		if candidate.kind != job.kind or candidate.key == job.key: continue
		if (candidate.segment > 0) != (job.segment > 0): continue
		if job.kind == "plan" and job.segment == 0 and held >= _models.plan.batch: continue
		var length := maxi(width,candidate.bytes)
		var next_tokens := maxi(tokens,mini(candidate.bytes+512,int(_models.choose.context)))
		if job.kind == "choose" and (chosen.size()+1)*next_tokens*262144 > quick_room: continue
		var cost := _cost(job.kind,length,chosen.size()+1,job.segment > 0)
		if cost > _limits.segment_us or bytes + candidate.bytes + 4096 > _limits.frame_bytes: continue
		if not _fits(rows,cost,chosen+[candidate.key]): continue
		chosen.append(candidate.key)
		width = length
		tokens = next_tokens
		bytes += candidate.bytes
		if job.kind == "plan" and job.segment == 0: held += 1
	return chosen

func capture() -> Dictionary:
	return {"side":_side,"actor":_actor,"recent":_recent,"last":_last_kind,"turn":_turn}.duplicate(true)

func restore(state: Dictionary) -> void:
	_side = state.side
	_actor = state.actor
	_recent = state.recent
	_last_kind = state.last
	_turn = state.turn

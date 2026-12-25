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

static func deadline(job: Dictionary) -> Dictionary:
	var business: Dictionary = job.q.deadline
	if business.is_empty() or job.until <= business.at:
		return {"at":job.until,"inclusive":false}
	return business

func capture() -> Dictionary:
	return {"side":_side,"actor":_actor,"recent":_recent,"last":_last_kind,"turn":_turn}.duplicate(true)

func restore(state: Dictionary) -> void:
	_side = state.side
	_actor = state.actor
	# A stored release does not prove identical hardware or concurrent load.
	_recent = {}
	_last_kind = state.last
	_turn = state.turn

static func _bucket(path: String, kind: String, width: int, count: int, continued: bool, parallel: bool) -> String:
	return JSON.stringify([path,kind,nearest_po2(width) if width>0 else 0,count,continued,parallel])

func account(batch: Dictionary, elapsed: int, now: int, local: bool) -> void:
	var share := float(elapsed)/batch.charges.size()
	var width := 0
	for i in batch.charges.size():
		var line: Dictionary = batch.charges[i]
		_charge(_actor,line.actor,now,share)
		_charge(_side,line.side,now,share)
		var result: Dictionary = batch.event.rows[i]
		width=maxi(width,int(result.get("length",line.get("length",0))))
	if batch.lane=="gpu":
		_last_kind=batch.model
		_turn+=1
	if not local: return
	var key := _bucket(batch.lane,batch.model,width,batch.charges.size(),batch.charges[0].continued,batch.parallel)
	_recent[key]=maxi(elapsed,ceili(float(_recent.get(key,0))*0.9))
	if width>0 and batch.charges.any(func(c): return c.get("length",0)==0):
		var cold := _bucket(batch.lane,batch.model,0,batch.charges.size(),batch.charges[0].continued,batch.parallel)
		_recent[cold]=maxi(elapsed,ceili(float(_recent.get(cold,0))*0.9))
func cost(path: String, job: Dictionary, width: int, rows: int, parallel: bool) -> int:
	var kind: String = "ane" if path=="ane" else job.kind
	var cold := int(_limits.get(kind+"_row_us",150000))*rows
	if parallel: cold+=ceili(cold*0.25)
	return int(_recent.get(_bucket(path,job.kind,width,rows,job.segment>0,parallel),cold))

func prepared(elapsed: int, parallel: bool) -> void:
	var key := _bucket("prepare","choose",0,1,false,parallel)
	_recent[key]=maxi(elapsed,ceili(float(_recent.get(key,0))*0.9))

func _assist(job: Dictionary, width: int, parallel: bool, known: bool) -> int:
	var duration := cost("ane",job,width,1,parallel)
	if known: return duration
	var key := _bucket("prepare","choose",0,1,false,parallel)
	return duration+int(_recent.get(key,ceili(float(_limits.get("prepare_cost",25000))*(1.25 if parallel else 1.0))))

func _left(job: Dictionary) -> int:
	if job.kind=="choose": return 1
	var tokens: int=job.get("length",int(_models.plan.context-_models.plan.output))
	return maxi(1,ceili(float(tokens)/_limits.prefill)+int(_models.plan.output)-job.segment)

static func _less(a: Dictionary, b: Dictionary) -> bool:
	if a.urgent!=b.urgent: return a.urgent
	if a.possible!=b.possible: return a.possible
	if a.urgent and a.slack!=b.slack: return a.slack<b.slack
	if a.turn!=b.turn: return a.turn
	if a.protected!=b.protected: return a.protected
	if a.side!=b.side: return a.side<b.side
	if a.actor!=b.actor: return a.actor<b.actor
	return a.job.order<b.job.order

func _rank(job: Dictionary, now: int, wait: int, prepared: bool, aux: bool) -> Dictionary:
	var edge := deadline(job)
	var length := int(job.get("length",0))
	var gpu := cost("gpu",job,length,1,false)
	var ane := cost("ane",job,length,1,false)
	var route: String=job.get("route","")
	var can_gpu := route!="ane" and gpu<=_limits.segment_us
	var can_ane: bool=aux and route!="gpu" and job.kind=="choose" and length<=352 and ane<=_limits.segment_us
	var transfer := maxi(0,ceili(float(job.bytes)/_limits.transfer_per_turn)-1)*int(_limits.get("resume_gap_us",35000))
	var total := wait+transfer+gpu*_left(job)
	var assisted := _assist(job,length,wait>0,prepared)+(0 if prepared else transfer)
	var best := total
	if can_ane and (not can_gpu or assisted<total): best=assisted
	var possible: bool = Deadlines.through(now+best,edge.at) if edge.inclusive else Deadlines.before(now+best,edge.at)
	var slack: int=edge.at-now-best
	var urgent: bool=possible and (slack<_limits.segment_us or (not edge.inclusive and slack==_limits.segment_us))
	return {"job":job,"key":job.key,"length":length,"slack":slack,"inclusive":edge.inclusive,
		"possible":possible,"urgent":urgent,"gpu":can_gpu,"ane":can_ane,"duration":gpu,
		"assist":assisted,"total":total,"best":best,"wait":wait,"transfer":transfer,
		"protected":not can_ane and now-job.entered>=_limits.segment_us,
		"turn":_turn>0 and job.kind!=_last_kind,"side":_service(_side,job.grant.side,now),
		"actor":_service(_actor,job.q.actor,now)}

static func _in_time(row: Dictionary, time: int) -> bool:
	var delay: int=time-row.best
	return delay<row.slack or (delay==row.slack and row.inclusive)

func _gpu(rows: Array, held: int, spare: int, omit: String, parallel: bool, small: bool) -> Dictionary:
	var group := {"keys":[],"time":0,"bytes":768,"width":0}
	var head := {}
	for r in rows:
		if r.key==omit or not r.gpu: continue
		var j: Dictionary = r.job
		if j.kind=="plan" and j.segment==0 and held>=_models.plan.batch: continue
		if not head.is_empty() and (head.kind!=j.kind or (head.segment>0)!=(j.segment>0)): continue
		if group.bytes+j.bytes+256>_limits.frame_bytes: continue
		var n := int(group.keys.size())+1
		var width := maxi(group.width,r.length)
		var reserve := maxi(width,group.get("reserve",0))
		if r.length==0: reserve=int(_models.choose.context)-1
		if j.kind=="choose" and n*reserve*262144>spare+int(_limits.quick_space): continue
		var duration := cost("gpu",j,width,n,parallel)
		if duration>_limits.segment_us: continue
		var candidate: Array = group.keys+[r.key]
		var hurts := false
		for other in rows:
			if other.key==omit or not other.gpu or not other.possible: continue
			var due: int=other.total+duration-(other.duration if other.key in candidate else 0)
			if not _in_time(other,due) and (other.key in group.keys or (other.urgent and other.key!=r.key and _in_time(other,other.total+group.time))):
				hurts=true
				break
		if hurts and not head.is_empty(): continue
		head=j
		group.keys=candidate
		group.time=duration
		group.width=width
		group.reserve=reserve
		group.bytes+=j.bytes+256
		if j.kind=="plan" and j.segment==0: held+=1
		if small or n>=_models[j.kind].batch: break
	return group

func _schedule(rows: Array, group: Dictionary, aux: String, price: int) -> Dictionary:
	var e := {"count":0,"times":[],"on_time":[]}
	for r in rows:
		var finish: int = r.total+group.time
		if r.key==aux: finish=price
		elif r.key in group.keys: finish-=r.duration
		elif not r.gpu: finish=r.assist+price+int(_limits.get("sampling_us",50000))
		var on_time := _in_time(r,finish)
		e.times.append(finish)
		e.on_time.append(on_time)
		if on_time: e.count+=1
	return e

func _gain(rows: Array, gpu: Dictionary, both: Dictionary, exclusive: String) -> bool:
	# An exclusive row has no GPU alternative. All other opportunities still count.
	for i in rows.size():
		if (exclusive=="" or rows[i].gpu) and gpu.on_time[i] and not both.on_time[i]: return false
	if exclusive!="": return true
	for i in rows.size():
		if rows[i].urgent and gpu.on_time[i]!=both.on_time[i]: return both.on_time[i]
	if both.count!=gpu.count: return both.count>gpu.count
	for i in rows.size():
		if both.times[i]!=gpu.times[i]: return both.times[i]<gpu.times[i]
	return false

func select(entry, now: int, extra: bool) -> Dictionary:
	refused.clear()
	var work = entry._work
	var host = entry._host
	var pressure = host.meter()
	var pending: Dictionary=entry._prep.slot
	var live: Dictionary=entry._batches
	var taken := {}
	var held := 0
	for batch in live.values():
		for key in batch.keys_order: taken[key]=true
	var gpu_free: bool=not live.has("gpu") and host.vacant("gpu")
	var ane_free: bool=extra and not live.has("ane") and host.vacant("ane")
	var delay := 0
	if not gpu_free:
		var busy: Dictionary=live.get("gpu",{})
		delay=maxi(int(_limits.get("sampling_us",50000)),busy.get("estimate",0)-maxi(0,now-busy.get("at",now)))
	var rows := []
	var background := []
	var prepared := {}
	for key in work.current.values():
		var job: Dictionary=work.jobs[key]
		if job.kind=="plan" and (job.state=="inflight" or (job.state=="queued" and (job.segment>0 or taken.has(key)))): held+=1
		if taken.has(key) or job.state!="queued" or job.has("terminal"): continue
		if job.get("route")=="ane" and host.awaiting_auxiliary(): continue
		var ready: bool=pending.get("key")==key and pending.state=="ready"
		var row := _rank(job,now,delay,ready,host.auxiliary())
		if not row.gpu and not row.ane:
			refused.append(key)
			continue
		if ready: prepared=row
		if job.has("purpose"): background.append(row)
		else: rows.append(row)
	var spare: int=host.space()
	var room: int=pressure.room()
	var restricted: bool=host.awaiting_auxiliary() or (host.auxiliary() and not extra)
	if rows.is_empty() and live.is_empty() and not restricted and spare>0 and (not host.auxiliary() or room>=pressure.cost("gpu")): rows=background
	rows.sort_custom(_less)
	var empty := {"keys":[],"time":0}
	var group := _gpu(rows,held,spare,"",live.has("ane"),restricted) if gpu_free else empty
	var grants := {"gpu":group.keys,"ane":[],"prepare":"","gpu_us":group.time,"ane_us":0}
	if not ane_free: return grants
	if not prepared.is_empty() and prepared.ane:
		var other := _gpu(rows,held,spare,prepared.key,true,false) if gpu_free else empty
		var price := cost("ane",prepared.job,prepared.length,1,not other.keys.is_empty() or not gpu_free)
		var charge: int=pressure.cost("ane")+(0 if other.keys.is_empty() else pressure.cost("gpu"))
		if price>_limits.segment_us or charge>room: return grants
		var first_only := rows.filter(func(r): return not r.gpu)
		if not prepared.gpu and not first_only.is_empty() and first_only[0].key!=prepared.key: return grants
		if _gain(rows,_schedule(rows,group,"",0),_schedule(rows,other,prepared.key,price),"" if prepared.gpu else prepared.key):
			grants={"gpu":other.keys,"ane":[prepared.key],"prepare":"","gpu_us":other.time,"ane_us":price}
		return grants
	if not pending.is_empty() or room<pressure.cost("prepare")+(0 if group.keys.is_empty() else pressure.cost("gpu")): return grants
	for row in rows:
		if not row.ane or row.key in group.keys: continue
		if row.job.get("prepared_attempt")==row.job.attempt and row.job.get("route")!="ane": continue
		var combined: bool=not gpu_free or not group.keys.is_empty()
		var predicted: int=_assist(row.job,row.length,combined,false)+row.transfer
		if not row.gpu or predicted<row.total+group.time:
			grants.prepare=row.key
			break
	return grants

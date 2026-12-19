extends RefCounted
## B4. Accept only grants from the player's sources. No world, mailboxes,
## other roles or combat records are available to the projection.
var _log: Array=[]
var _terms: Array
var _roster: Array
var _life: int
var _last: Dictionary={}
var _cursor:=0
var _time:=-1

func _init(access:Array,roster:Array,life:int):
	_terms=access.duplicate(true)
	_roster=roster.duplicate()
	_life=life

func rights(at:int) -> Dictionary:
	var current:Dictionary={}
	for grant in _terms:
		if grant.at<=at: current.merge(grant,true)
	return current

# The creation term and grant travel with the evidence, including late packets.
func accept(at:int,grant:Dictionary) -> void:
	var item:=grant.duplicate(true)
	item.at=at
	item.term=item.get("term",rights(at).term)
	_log.append(item)

func _blank(access:Dictionary) -> Dictionary:
	return {"access":access,"markers":{},"reports":[],"orders":[],"feedback":{},
		"flashes":{},"sources":{},"corrections":{},"contacts":{},"unread":{},"objective":""}

func _allowed(e:Dictionary,access:Dictionary) -> bool:
	return (not e.get("private",false) or e.term==access.term) and not e.get("grant","") in access.get("revoked",[])

func _merge(state:Dictionary,e:Dictionary) -> void:
	var a:Dictionary=state.access
	if not _allowed(e,a) or e.get("who","") in a.get("hidden",[]): return
	match e.kind:
		"order":
			var order:Dictionary=e.order.duplicate(true)
			order.targets=order.targets.filter(func(w):return w not in a.get("hidden",[]))
			state.orders.append(order)
		"objective":
			state.objective=e.text
		"friend":
			var u:Dictionary=state.markers.get_or_add(e.who,{"channel":"status"})
			if a.get("position",true) and e.has("p") and e.seen>u.get("seen",-1):
				u.merge({"seen":e.seen,"lane":e.lane,"p":e.p,"position_at":e.at},true)
			if a.get("health",true) and e.has("hp") and e.seen>u.get("checked",-1):
				u.merge({"checked":e.seen,"hp":e.hp,"health_at":e.at},true)
			if a.get("effects",true) and e.get("fire",false) and e.has("p"):
				state.flashes[e.who]=e.at
		"notice":
			state.unread[e.ticket]=e.title
		"opened": state.unread.erase(e.ticket)
		"feedback":
			var key:=str(e.version)+"/"+str(e.who)
			var history:Array=state.feedback.get_or_add(key,[])
			history.append({"at":e.at,"kind":e.stage,"text":e.text,"attempt":e.attempt})
		"report":
			var r:Dictionary=e.report
			if r.get("origin","") in a.get("hidden",[]) or r.who in a.get("hidden",[]): return
			if r.channel=="status" and (not a.get("health",true) or e.get("subject","") in a.get("hidden",[])): return
			if r.channel=="sensor" and not a.get("alerts",true): return
			if e.get("restricted",false) and not a.get("originals",true): return
			var line:=r.duplicate(true)
			line.at=e.at
			if e.has("point") and not a.get("contacts",true):
				if not e.has("summary"): return
				line=e.summary.merged({"at":e.at},true)
			line.erase("attempt")
			state.reports.append(line)
			if line.has("ref"): state.sources[line.ref]=true
			if line.has("corrects"): state.corrections[line.corrects]=true
			if not e.has("point") or not a.get("contacts",true): return
			var p:Dictionary=e.point
			var key:String=p.contact
			var list:Array=state.contacts.get_or_add(key,[])
			if not list.any(func(x):return x.ref==p.ref): list.append(p)

func _collect(at:int,access:Dictionary) -> Dictionary:
	# Rebuild from authorised records on a rewind or permission revision.
	if _time>at or _last.get("access")!=access:
		_last=_blank(access)
		_cursor=0
	while _cursor<_log.size() and _log[_cursor].at<=at:
		_merge(_last,_log[_cursor])
		_cursor+=1
	_time=at
	return _last

func view(at:int) -> Dictionary:
	var access:=rights(at)
	var state:=_collect(at,access)
	var markers:Dictionary=state.markers.duplicate(true)
	var effects:=[]
	var fired:=[]
	var conflicts:=[]
	var roster:=_roster.filter(func(w):return w not in access.get("hidden",[]))
	for who in markers.keys():
		if who not in roster:
			markers.erase(who)
			continue
		var u:Dictionary=markers[who]
		u.old=not u.has("p") or at-u.get("seen",0)>_life
		u.health_current=u.has("hp") and (u.hp==0 or at-u.checked<=_life)
		u.follow=not u.old and access.get("follow",true)
		if not u.old and at-state.flashes.get(who,-1000000)<550000:
			fired.append(who)
			effects.append({"visual":"fire","who":who,"p":u.p})
	for key in state.contacts:
		var latest:Dictionary={}
		for p in state.contacts[key]:
			if state.corrections.has(p.ref): continue
			if p.seen>latest.get("seen",-1) or p.has("corrects") and latest.get("ref")==p.corrects:
				latest=p.duplicate(true)
			elif p.seen==latest.seen and (p.p!=latest.p or p.status!=latest.status):
				latest.conflict=true
		if latest.is_empty(): continue
		latest.old=at-latest.seen>_life
		if latest.get("conflict",false): conflicts.append(key)
		else: markers[key]=latest
	var reports:Array=[]
	for line in state.reports:
		if line.who not in roster and line.who in _roster: continue
		reports.append(line.duplicate(true))
		if line.tone=="sound" and at-line.at<550000 and access.get("audio",true):
			effects.append({"sound":"direction","text":line.text})
	for cue in effects: cue.epoch=access.at
	return {"at":at,"term":access.term,"markers":markers,"orders":state.orders.duplicate(true),
		"roster":roster,"reports":reports,"feedback":state.feedback.duplicate(true),
		"objective":state.objective,"unread":state.unread.duplicate(true),"shots":[],"effects":effects,
		"conflicts":conflicts,"fired":fired,"sources":state.sources.size(),"epoch":access.get("at",0)}

# Check a queued presentation request against the current audience as well
# as the effect lifetime. No hidden object is required to play a cue.
func release(request:Dictionary,at:int) -> bool:
	if request.get("epoch")!=rights(at).at: return false
	return request in view(at).effects

func save() -> Dictionary:
	return {"terms":_terms.duplicate(true),"log":_log.duplicate(true),"size":_log.size()}

func restore(data:Dictionary,at:int) -> bool:
	if data.get("terms")!=_terms or not data.get("log") is Array or data.log.size()!=data.get("size"): return false
	var t:=-1
	for e in data.log:
		if not e.has_all(["kind","at","term"]) or e.at<t or e.at>at: return false
		if e.kind=="report" and (not e.has("report") or e.report.get("seen",at+1)>e.at): return false
		t=e.at
	_log=data.log.duplicate(true)
	return true

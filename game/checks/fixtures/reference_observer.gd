extends RefCounted
## Exhaustive dual-bridge control. Evaluate every ray, then build one set
## of distinct observations per person. Uses only shared geometry / hearing.
const Ray=preload("res://cognition/sight.gd")
const Hearing=preload("res://cognition/attention.gd")
var local := false
var _rows := {}
var _hearing=Hearing.new()
var _ray=Ray.new()

func _init(_run,ids):
	for id in ids:
		_rows[id]={"visible":{},"last":-1,"until":0,"pending":[],"sequence":0,"tracks":{},
			"observations":[],"misses":[],"interrupts":[]}

func _append(who,at,kind,field,value,detail):
	var r=_rows[who]
	r.sequence+=1
	var item={"id":who+"/"+str(r.sequence),"seen":at,"kind":kind,"field":field,
		"value":value,"precision":detail.get("precision","本人确认")}
	if detail.has("position"):
		item.merge({"position":detail.position,"status":detail.status})
	r.observations.append(item)
	r.pending.append(item)

func observe(who,frame,work,cues):
	var r=_rows[who]
	if frame.at<=r.last: return
	var batch={}
	for cue in cues:
		if not batch.has(cue.source): batch[cue.source]=cue
	var before=r.visible
	r.visible={}
	r.last=frame.at
	for cue in batch.values():
		var name=cue.field
		if cue.kind=="听觉":
			var d=frame.poses[who].position.distance_to(cue.point)
			var response=_hearing.sound(cue.strength/(1.0+d/300.0),work.focus,work.condition)
			if response=="miss":
				r.misses.append({"at":frame.at,"why":"未留意响声"})
				continue
			if response=="interrupt" and frame.at>r.until:
				r.interrupts.append(frame.at)
				r.until=frame.at+_hearing.break_time
		else:
			if not _ray.visible(frame,who,cue.point,false) or not work.look: continue
			if not r.tracks.has(cue.object):
				r.tracks[cue.object]="接触"+str(r.tracks.size()+1)
			name=r.tracks[cue.object]
		var key=cue.kind+"/"+name
		r.visible[key]=cue.value
		if cue.kind=="听觉" or before.get(key)!=cue.value:
			_append(who,frame.at,cue.kind,name,cue.value,cue)

func feel(who,at,source,value):
	if _rows[who].get("last_body")!=source:
		_rows[who].last_body=source
		_append(who,at,"身体","body",value,{})

func observed_fields(who,kind):
	var result=[]
	for k in _rows[who].visible:
		if k.get_slice("/",0)==kind: result.append(k.substr(kind.length()+1))
	return result

func resolve(who,field,at):
	var r=_rows[who]
	if at==r.last and field in observed_fields(who,"视觉"):
		for target in r.tracks:
			if r.tracks[target]==field: return target
	return ""

func handover(who,accept):
	var row=_rows[who]
	var delivered=0
	for item in row.pending:
		if not accept.call(who,item.duplicate(true)): break
		delivered+=1
	row.pending=row.pending.slice(delivered)

func save():
	return _rows.duplicate(true)

func restore(data,at):
	if data.size()!=_rows.size(): return false
	for k in _rows:
		if not data.has(k) or data[k].last>at: return false
	_rows=data.duplicate(true)
	return true

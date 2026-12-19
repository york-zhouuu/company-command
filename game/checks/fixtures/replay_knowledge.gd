extends "res://communication/knowledge.gd"
## B4 reference. Store separate fact streams by owner and field. The public
## presentation policy is shared. No production projection or cursor is used.
var _streams:={}
var _size:=0
func accept(at:int,grant:Dictionary) -> void:
	var fact:=grant.duplicate(true)
	fact.at=at
	if not fact.has("term"): fact.term=rights(at).term
	_streams.get_or_add(fact.kind,[]).append([_size,fact])
	_size+=1

func _collect(at:int,access:Dictionary) -> Dictionary:
	var result:=_blank(access)
	for kind in _streams:
		for entry in _streams[kind]:
			var e:Dictionary=entry[1]
			if e.at>at: break
			if not _allowed(e,access) or e.get("who","") in access.get("hidden",[]): continue
			if kind=="friend":
				var u:Dictionary=result.markers.get_or_add(e.who,{"channel":"status"})
				if e.has("p") and access.get("position",true):
					if e.seen>u.get("seen",-1):
						u.p=e.p
						u.lane=e.lane
						u.seen=e.seen
						u.position_at=e.at
					if e.get("fire",false) and access.get("effects",true): result.flashes[e.who]=e.at
				if e.has("hp") and access.get("health",true) and e.seen>u.get("checked",-1):
					u.hp=e.hp
					u.checked=e.seen
					u.health_at=e.at
			elif kind=="feedback":
				var k:=str(e.version)+"/"+str(e.who)
				result.feedback.get_or_add(k,[]).append({"at":e.at,"text":e.text,"kind":e.stage,"attempt":e.attempt})
			else:
				_merge(result,e)
	return result

func save() -> Dictionary:
	var log:=[]
	log.resize(_size)
	for list in _streams.values():
		for item in list: log[item[0]]=item[1].duplicate(true)
	return {"terms":_terms.duplicate(true),"log":log,"size":_size}

func restore(data:Dictionary,at:int) -> bool:
	if data.get("terms")!=_terms or data.get("log",[]).size()!=data.get("size"): return false
	for e in data.log:
		if not e.has_all(["at","term","kind"]) or e.at>at: return false
		accept(e.at,e)
	return true

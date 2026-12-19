extends RefCounted
## C2. Participant IDs are stable. Display names and duties are not identity.
var people:={}
var terms:=[]
var _post:String
var _eligible:Array
var _timeline:Array
var _initial:Dictionary

func _init(cfg:Dictionary):
	_post=cfg.get("command",{}).get("post","")
	_eligible=cfg.get("command",{}).get("deputies",[]).duplicate()
	_initial=cfg.leaders.duplicate()
	_timeline=cfg.posts.duplicate(true)
	for id in cfg.roster:
		people[id]={"id":id,"name":cfg.get("callsigns",{}).get(id,id),"body":id}
	if _post!="":
		terms.append({"who":holder(_post,0),"number":1,"at":0,"post":_post})

func holder(post:String,at:int) -> String:
	if post==_post and not terms.is_empty():
		for i in range(terms.size()-1,-1,-1):
			if terms[i].at<=at: return terms[i].who
	var result:String=_initial.get(post,post)
	for change in _timeline:
		if change.post==post and change.at<=at: result=change.actor
	return result

func incumbent() -> Dictionary:
	return {} if terms.is_empty() else terms.back().duplicate()

func casualty(who:String,at:int,world) -> Dictionary:
	if terms.is_empty() or terms.back().who!=who: return {}
	var vacancy:={"post":_post,"at":at,"who":"","number":terms.back().number+1,"former":who}
	for id in _eligible:
		if id in people and world.read(id,["hp"]).get("hp",0)>0:
			vacancy.candidate=id
			break
	terms.append(vacancy)
	return vacancy.duplicate()

func accept(actor:String,ticket:Dictionary,at:int) -> void:
	terms.append({"who":actor,"at":at,"number":ticket.number+1,"post":_post})

func restore(records:Array,at:int) -> bool:
	if records.is_empty(): return terms.is_empty()
	if terms.is_empty() or terms.front()!=records.front(): return false
	for i in records.size():
		var row:Dictionary=records[i]
		if row.number!=i+1 or row.at>at or row.post!=_post: return false
		if i>0:
			var prior:Dictionary=records[i-1]
			if row.at<prior.at: return false
			if row.who=="":
				if row.former!=prior.who: return false
			elif row.who!=prior.get("candidate","") or row.who not in _eligible: return false
	terms=records.duplicate(true)
	return true

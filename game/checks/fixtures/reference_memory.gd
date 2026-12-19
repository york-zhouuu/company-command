extends RefCounted
## Independent forward fold over personal events for the bridge protocol.
## No dependency on the main ledger or its retrieval implementation.
var indexed:=false
var _book:={}
func _init(ids):
	for who in ids:
		_book[who]={"entries":[],"recalls":[],"briefs":[],"mail":{},"attempts":[],"impressions":[]}

func has_notice(who:String,key:String,arrived:int) -> bool:
	return _book.get(who,{}).get("mail",{}).get(key,{}).get("arrived",-1)==arrived

func deliver(who,key,title,arrived):
	_book[who].mail[key]={"title":title,"arrived":arrived}

func receive(who,e):
	return remember(who,e,e.seen)

func remember(who,e,at):
	if max(e.get("arrived",0),e.seen)>at: return false
	for other in _book[who].entries:
		if e.id==other.id: return true
	var copy=e.duplicate(true)
	copy.processed=at
	copy.origin=e.get("origin",e.id)
	_book[who].entries.append(copy)
	return true

func material(who,at,purpose,fields,scope=""):
	var items={}
	var version=""
	for e in _book[who].entries:
		if e.processed>at: continue
		if e.kind==scope: version=e.id
		if e.field in fields and (not items.has(e.field) or e.seen>=items[e.field].seen):
			items[e.field]=e
	var out={"who":who,"at":at,"purpose":purpose,"fields":{},"facts":[],"scope":scope,"version":version}
	for key in fields:
		out.fields[key]=items.get(key,{}).get("id","")
		if items.has(key): out.facts.append(items[key].duplicate(true))
	return out

func current(who,draft,at):
	var doc=material(who,at,draft.purpose,draft.fields.keys(),draft.scope)
	return who==draft.who and at>=draft.at and doc.fields==draft.fields and doc.version==draft.version

func review(who,at):
	var row=_book[who]
	var view={"entries":row.entries.filter(func(e):return e.processed<=at)}
	for key in ["recalls","attempts","briefs","impressions"]:
		view[key]=row[key].filter(func(e):return e.at<=at)
	return view.duplicate(true)

func save():
	return _book.duplicate(true)

func restore(data,at):
	if data.size()!=_book.size(): return false
	for row in data.values():
		if row.entries.any(func(e):return e.processed>at): return false
	_book=data.duplicate(true)
	return true

extends RefCounted
## D5. Public parent versions live in the issuing book. Only processed
## assignments can become post duties. Children are never player orders.
var duty:={}
var children:=[]
var confirmed:=[]
var achievements:=[]
var post_version:=0
var history:=[]

func process(order:Dictionary,who:String,at:int) -> bool:
	if order.version<=post_version: return false
	post_version=order.version
	duty=order.duplicate(true) if order.has("post") else {}
	history.append({"who":who,"phase":"assigned" if not duty.is_empty() else "release","at":at,"version":post_version})
	return true

func brief() -> Dictionary:
	if duty.is_empty(): return {}
	var assigned:=[]
	for c in children:
		if c.version==duty.version: assigned.append(c.targets.front())
	# Only receipts actually opened at the post. Arrival on the ground
	# and transport state are deliberately absent from this brief.
	var replies:=[]
	for e in confirmed:
		if e.version==duty.version: replies.append(e.who)
	return {"mission":duty.duplicate(true),"assigned":assigned,"confirmed":replies}

func assign(officer:Dictionary,member:String,at:int) -> Dictionary:
	if member in brief().assigned: return {}
	var text:String=duty.text+" · "+member+"增援"
	var child:={"issuer":officer.who,"post_id":officer.post,"term":officer.number,
		"parent":duty.version,"version":duty.version,"targets":[member],"lane":duty.lane,
		"limit":"","plan":0,"at":at,"original":text,"text":text,"deadline":duty.deadline}
	children.append(child.duplicate(true))
	history.append({"who":officer.who,"phase":"dispatch","to":member,"at":at,"version":duty.version})
	return child

func acknowledge(version:int,member:String,at:int) -> void:
	if duty.get("version")!=version or member not in brief().assigned: return
	if confirmed.any(func(e):return e.version==version and e.who==member): return
	confirmed.append({"version":version,"who":member,"at":at})

func arrived(who:String,version:int,at:int) -> void:
	if achievements.any(func(e):return e.who==who and e.version==version): return
	achievements.append({"who":who,"version":version,"at":at})

func save() -> Dictionary:
	return {"duty":duty,"post":post_version,"history":history,"children":children,
		"confirmed":confirmed,"achievements":achievements}.duplicate(true)

func restore(data:Dictionary,orders:Array,at:int) -> bool:
	if not data.has_all(["post","duty","children","confirmed","history","achievements"]): return false
	post_version=data.post
	if post_version<0 or post_version>orders.size(): return false
	if post_version>0 and orders[post_version-1].has("post"): duty=orders[post_version-1].duplicate(true)
	if duty!=data.duty: return false
	for c in data.children:
		if c.at>at or c.version<1 or c.version>post_version or c.version!=c.parent: return false
		var parent:Dictionary=orders[c.version-1]
		if c.targets.size()!=1 or c.targets[0] not in parent.get("grant",[]) or c.lane!=parent.lane: return false
	for e in data.confirmed+data.history+data.achievements:
		if e.at>at or e.version<1 or e.version>orders.size(): return false
	children=data.children.duplicate(true)
	confirmed=data.confirmed.duplicate(true)
	history=data.history.duplicate(true)
	achievements=data.achievements.duplicate(true)
	return true

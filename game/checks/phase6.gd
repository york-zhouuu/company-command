extends "res://checks/combat_trial.gd"
const H="贺宁"
const C="陈越"
const B="方原"

func delegated(index:int,parts=Parts.new()):
	samples.clear()
	var g=start(index,{},parts)
	step(g,5000000)
	assert(g.entrust("ask-once") and g.entrust("ask-once"))
	assert(g.orders.size()==1)
	step(g,5700000)
	assert(g.book.duties.duty.is_empty())
	return g

func conclude(g,label:String) -> Dictionary:
	step(g,END)
	var decisions:Array=g.roles.decisions.log.filter(func(e):return e.kind=="command")
	var summary:={"terms":g.radio.roster.terms,"duties":g.book.duties.save(),"decisions":decisions,
		"legs":g.communications(END).filter(func(e):return e.kind in ["assignment","acknowledge","mission","appointment"])}
	var r:=record(g,label,summary)
	print("issued ",summary.duties.children.map(func(m):return [m.at,m.issuer,m.targets])," terms ",summary.terms.map(func(t):return [t.at,t.who]))
	return r

func _initialize():
	var g=delegated(7)
	step(g,5900000)
	assert(g.book.duties.children.size()==1 and g.roles.destinations.is_empty())
	assert(not g.book.propose("林川",1,C,5900000))
	assert(not g.book.propose(B,1,H,5900000))
	assert(g.situation(5900000).orders.size()==1)
	assert(not g.situation(5900000).reports.any(func(r):return "已派" in r.text))
	var authorized:=conclude(g,"authorized")
	g=delegated(8)
	step(g,6900000)
	assert(not g.book.propose(B,1,H,6900000))
	assert(g.situation(6900000).reports.any(func(r):return "申请连部" in r.text))
	var restricted:=conclude(g,"request")
	assert(restricted.detail.duties.children.is_empty())
	g=delegated(8)
	step(g,7000000)
	assert(g.dispatch(0))
	var direct:=conclude(g,"player takes responsibility")
	assert("advance" in phases(direct,H))
	var successor:=conclude(delegated(9),"succession")
	assert(successor.detail.terms.size()>=3)
	var brief:Dictionary=samples.filter(func(e):return e.kind=="command" and e.who==C).front()
	assert(brief.material.facts.all(func(e):return e.field=="duty" or e.field=="body"))
	assert(successor.detail.duties.children.size()==1 and successor.detail.duties.children.front().issuer==C)
	var empty:=conclude(delegated(10),"vacant")
	assert(empty.detail.terms.back().who=="" and empty.detail.duties.children.is_empty())
	var retry:=conclude(delegated(11),"review")
	assert(retry.detail.duties.children.size()==2)
	g=delegated(9)
	var death:int=successor.detail.terms[1].at
	step(g,death+100000)
	assert(g.radio.roster.incumbent().who=="")
	g=recover(g)
	var reloaded:=conclude(g,"restore during vacancy")
	assert(reloaded.detail==successor.detail and reloaded.losses==successor.losses)
	g=delegated(7)
	step(g,6300000)
	g=recover(g)
	var saved:=conclude(g,"restore child in flight")
	assert(saved.detail==authorized.detail and saved.losses==authorized.losses)
	g=delegated(9)
	step(g,7000000)
	assert(g.dispatch(-1))
	var cancel:=conclude(g,"revoke")
	assert(cancel.detail.duties.children.is_empty())
	var ports=Parts.new()
	ports.decision_ports.command=func(_packet):return {"choice":"assign/unauthorized"}
	var invalid:=conclude(delegated(7,ports),"invalid target")
	assert(invalid.detail.duties.children.is_empty())
	var custom=Parts.new()
	custom.decision_ports.command=func(packet):
		return {"choice":"assign/"+H} if packet.request.review else {"choice":"wait","review_after":1200000}
	var later:=conclude(delegated(7,custom),"officer sets review")
	assert(later.detail.duties.children.front().at==7000000)
	g=start(7,{"links":{B:{"relay_delay":8000000}},"callsigns":{B:"同名",C:"同名"}})
	step(g,5000000)
	g.entrust()
	var obsolete:=conclude(g,"old term in transit")
	assert(obsolete.detail.legs.any(func(e):return e.kind=="assignment" and e.state=="failed"))
	assert("advance" not in phases(obsolete,H))
	var disrupted=Drills.configure(Channels.setup(0),9).command
	disrupted.succession_link=false
	g=start(9,{"command":disrupted})
	step(g,5000000)
	g.entrust()
	var missing:=conclude(g,"appointment lost")
	assert(missing.detail.terms.back().who=="")
	for instant in [1700000,2000000,2500000,3000000,5000000]:
		var joint=start(Drills.JOINT)
		step(joint,instant)
		assert(joint.entrust())
		var combined:=conclude(joint,"combined "+str(instant))
		assert(combined.actions.any(func(e):return e.phase=="blocked"))
		assert(combined.detail.decisions.any(func(e):return e.waited>0))
		assert(combined.detail.duties.children.size()==2)
		if instant in [2000000,5000000]:
			var bypass=start(Drills.JOINT)
			step(bypass,instant)
			assert(bypass.dispatch(0))
			var straight:=conclude(bypass,"direct "+str(instant))
			assert(straight.detail.duties.children.is_empty())
		if instant==5000000:
			var other=start(Drills.JOINT)
			step(other,instant)
			assert(other.entrust())
			step(other,9000000)
			var loaded:=conclude(recover(other),"combined reload")
			assert(loaded.actions==combined.actions and loaded.losses==combined.losses)
	print("PASS delegated authority, actual casualties, succession, missed feedback and replay")
	quit()

extends RefCounted
## Scenario and public appointments. Only the exercise knows these names and times.
const Field=preload("res://bridges/field.gd")
const HQ="连部"
const S=1000000
const MODES=["班长转报","直报对照","转报前核实","首令受阻","伤情停更","仅报伤情","单向通信","接任与撤权","双方协作","岗位暂存","发报中断","限制原件"]
const NORTH="一班长"
const SOUTH="二班长"

static func setup(index:int, drill:int=0) -> Dictionary:
	var cfg:=Field.exercise(drill)
	cfg.channel=index
	cfg.routed=index!=1
	cfg.replies=true
	cfg.operation=100000
	cfg.links={}
	var leader:String=Field.POST[1]
	var last:String=Field.RESERVE[1]
	match index:
		2: cfg.get_or_add("rules",{}).get_or_add(leader,{}).forward="verify"
		3: cfg.links[last]={"delivery":32*S}
		4: cfg.links[Field.POST[3]]={"health":false}
		5: cfg.links[Field.RESERVE[0]]={"position":false}
		6: cfg.links[last]={"send":false}
		7: cfg.access=[{"at":6*S,"term":2,"position":false,"contacts":false}]
		8:
			cfg.partners={"敌北1":"敌北5"}
			cfg.patrol={"敌北5":5*S}
		9: cfg.posts=[{"at":0,"post":NORTH,"actor":""},{"at":3*S,"post":NORTH,"actor":leader}]
		10: cfg.links[Field.POST[3]]={"operation":4*S}
		11: cfg.attachments=true
	return cfg

static func deployment(cfg:Dictionary) -> Dictionary:
	var c:=cfg.duplicate(true)
	c.leaders={NORTH:Field.POST[1],SOUTH:Field.POST[2]}
	c.posts=c.get("posts",[])
	c.access=[{"at":0,"term":1}]+c.get("access",[])
	c.routed=c.get("routed",false)
	c.routes={Field.POST[0]:NORTH,Field.POST[3]:SOUTH} if c.routed else {}
	c.roster=Field.BLUE.duplicate()
	c.reserve=Field.RESERVE.duplicate()
	c.links=c.get("links",{})
	c.partners=c.get("partners",{})
	c.deadline=c.get("deadline",6*S)
	return c

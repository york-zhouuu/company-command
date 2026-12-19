extends RefCounted
## Each setup is separate from the information delivered to participants.
const Field=preload("res://bridges/field.gd")
const LABELS=["常规","桥面受损","受阻待命","便道封闭","并行判断","顺序判断","答复超时"]

static func configure(cfg:Dictionary,index:int) -> Dictionary:
	cfg.drill=index
	if index in [1,2,3]:
		cfg.approach={"id":"north-ramp","lane":0,"edge":58.0,"via":Vector2(72,102),
			"width":2.0,"side":0.5 if index==3 else 1.2,"search":1100000,"fragile":true}
		if index==2:
			for actor in Field.RESERVE:
				cfg.get_or_add("rules",{}).get_or_add(actor,{}).route="report"
	if index in [4,5,6]:
		cfg.pools={"limits":{"reason":2 if index==4 else 1},"order":{"pool":"reason","timeout":5000000 if index==6 else 12000000}}
		for actor in Field.RESERVE:
			cfg.get_or_add("rules",{}).get_or_add(actor,{}).order_delay=4000000
	return cfg

static func damage(world,run:String,site:Dictionary,shots:Array,at:int) -> void:
	if not site.get("fragile",false) or shots.is_empty(): return
	if world.read(site.id,["width"]).width<=0: return
	for shot in shots:
		if shot.lane==site.lane:
			world.commit(run,at,"impact/%d"%at,"passage_damage",{site.id:{"width":0.0}},{},{"shot":shot})
			return

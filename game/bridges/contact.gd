extends RefCounted
## Physical cues enter here. Only private observer-local evidence leaves.
const Field = preload("res://bridges/field.gd")
var senses
var memory
var watch: int
var patrol:Dictionary={}
var walls: Array

func _init(parts, session, ids: Array, focus: int, cover: Array=Field.WALLS) -> void:
	walls=cover.duplicate(true)
	senses = parts.perception(session.run,ids)
	memory = parts.memory(ids)
	watch = focus

func scan(rows: Dictionary, at: int, last_shots: Array, checks:Dictionary={}) -> void:
	var frame := {"at":at,"poses":{},"walls":walls}
	var signals := [[],[]]
	for id in rows:
		var u: Dictionary = rows[id]
		var side := int(id not in Field.BLUE)
		frame.poses[id] = {"position":u.p,"face":Vector2.RIGHT if side==0 else Vector2.LEFT}
		if u.lane<0:
			continue
		var pos: Vector2 = u.p.snapped(Vector2(4,4))
		var state := "倒地" if u.hp==0 else "活动"
		signals[1-side].append({"point":u.p,"object":id,"source":"visual/"+id,
			"field":"","kind":"视觉","position":pos,"precision":"约四米网格",
			"status":"down" if u.hp==0 else "active","value":state+" · "+str(pos)})
	for cues in signals:
		cues.sort_custom(func(a,b): return a.position<b.position)
	for who in rows:
		var u: Dictionary = rows[who]
		if u.hp<=0 or u.lane<0:
			continue
		var side := int(who not in Field.BLUE)
		var looking: bool = checks.has(who) or side==1 or u.lane==watch or not u.target.is_empty() or at%3000000==0
		if patrol.has(who) and not checks.has(who) and u.target.is_empty():
			looking=at%patrol[who]==0
		var work := {"look":looking,"focus":0.0 if looking else 0.55,"condition":1.0 if u.hp==2 else 0.8}
		if u.moving and not checks.has(who):
			work.focus += 0.35
			work.look = looking and at%200000==0
		var cues: Array = signals[side].duplicate()
		cues.append_array(_sounds(who,u.p,last_shots))
		senses.observe(who,frame,work,cues)
		senses.handover(who,memory.receive)

func _sounds(who: String, here: Vector2, shots: Array) -> Array:
	var sounds := []
	for shot in shots:
		if shot.by==who:
			continue
		sounds.append({"point":shot.from,"kind":"听觉","field":"sound/"+str(shot.lane),
			"value":Field.NAME[shot.lane]+"方向有枪声","strength":1.35,"precision":"方向",
			"source":"sound/"+shot.by,"instant":true})
	# Strength after attenuation, then public direction for ties.
	sounds.sort_custom(func(a,b):
		var da := here.distance_squared_to(a.point)
		var db := here.distance_squared_to(b.point)
		return da<db if da!=db else a.field<b.field)
	return sounds

func injury(loss: Dictionary, at: int) -> void:
	if loss.hp>0:
		senses.feel(loss.id,at,str(at),"本人负伤")
		senses.handover(loss.id,memory.receive)

func current_view(who: String, at: int) -> Dictionary:
	var fields: Array = senses.observed_fields(who,"视觉")
	fields.append_array(senses.observed_fields(who,"听觉"))
	return memory.material(who,at,"现场",fields,"视觉")

func save() -> Dictionary:
	return {"senses":senses.save(),"memory":memory.save()}

func restore(data: Dictionary, at: int) -> bool:
	if not data.has_all(["senses","memory"]):
		return false
	return senses.restore(data.senses,at) and memory.restore(data.memory,at)

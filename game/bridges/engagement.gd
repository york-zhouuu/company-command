extends RefCounted
## A single frame of movement, then one simultaneous exchange. Both sides
## acquire targets from personal evidence. No sequence of scripted casualties.
const Field = preload("res://bridges/field.gd")

static func maneuver(rows: Dictionary, destinations: Dictionary) -> Dictionary:
	var changes := {}
	for id in rows:
		var u: Dictionary = rows[id]
		if u.hp==0:
			continue
		var step := 1.8 if u.hp==2 else 1.15
		if id not in Field.BLUE and u.p.x>Field.LINE:
			# Advance cautiously during contact. The next aim uses the new pose.
			if not u.target.is_empty():
				step *= 0.27
			changes[id] = {"p":Vector2(maxf(Field.LINE,u.p.x-step),u.p.y)}
		elif id in Field.RESERVE and destinations.has(id):
			var order: int=destinations[id]
			var post := Field.position(id,order)
			if u.p!=post or u.lane!=order:
				var next: Vector2 = u.p.move_toward(post,step)
				changes[id] = {"p":next,"moving":next!=post,"lane":order}
	return changes

# If two people fire together, both shots stand even when one shooter falls.
# Apply at most one lethal transition per victim, including combined hits.
static func exchange(rows: Dictionary, contacts: Dictionary, at: int) -> Dictionary:
	var shots := []
	var hits := {}
	var changes := {}
	for id in rows:
		var u: Dictionary = rows[id]
		if u.hp<=0:
			continue
		var target: String = contacts.get(id,"")
		if target!=u.target:
			var ready := maxi(u.ready,at+1200000)
			changes[id] = {"target":target,"ready":ready}
		elif not target.is_empty() and at>=u.ready:
			shots.append({"by":id,"to":target,"from":u.p,"end":rows[target].p,"lane":u.lane})
			hits.get_or_add(target,[]).append(id)
			changes[id] = {"ready":at+(2600000 if u.hp==2 else 3600000)}
	var losses := []
	for id in hits:
		var u: Dictionary = rows[id]
		var update: Dictionary = changes.get_or_add(id,{})
		update.hp = maxi(0,u.hp-hits[id].size())
		if update.hp==0:
			update.merge({"target":"","ready":0,"moving":false},true)
		else:
			update.ready = maxi(at,update.get("ready",u.ready))+500000
		losses.append({"id":id,"lane":u.lane,"by":hits[id],"hp":update.hp})
	return {"write":changes,"shots":shots,"losses":losses}

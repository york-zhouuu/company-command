extends RefCounted
## B1 directional continuity. A locally covered member cannot extend the route.
const Vault = preload("../runtime/vault.gd")
var current := {}
var changes := []
var next := -1
var revision := 0
var received := 0

func resolve(service, directory, catalog, now: int) -> Dictionary:
	var links := {}
	var groups: Dictionary = directory.groups.call(now)
	next = directory.deadline.call(now)
	for group in groups.values():
		for actor in group:
			if links.has(actor): continue
			var term: Dictionary = service.term_for(actor)
			if term.is_empty(): continue
			for endpoint in catalog.stations:
				if directory.holder.call(endpoint.post,now).is_empty(): continue
				var target := {"kind":"post","id":endpoint.post}
				if not service.authority.permits_target(actor,target,endpoint.channel,now): continue
				var path: Dictionary = service.network.path_window({"actor":actor,"channel":endpoint.channel,"target":target})
				if path.is_empty(): continue
				if links.has(actor) and links[actor].delay<=path.delay+catalog.rules.delay: continue
				links[actor] = {"term":term.term,"via":actor,"delay":path.delay+catalog.rules.delay,"until":path.until,"channel":endpoint.channel}
	if catalog.rules.local_range>0:
		var direct := links.duplicate(true)
		for group in groups.values():
			for actor in group:
				if direct.has(actor): continue
				var term: Dictionary = service.term_for(actor)
				if term.is_empty(): continue
				for bridge in group:
					if not direct.has(bridge): continue
					var route: Dictionary = direct[bridge]
					var rule: Dictionary = service.catalog.channels[route.channel].duplicate(true)
					rule.range = catalog.rules.local_range
					var local: Dictionary = service.view.link(rule,actor,bridge)
					if local.is_empty() or (links.has(actor) and links[actor].delay<=route.delay+local.delay): continue
					links[actor] = {"term":term.term,"via":bridge,"delay":route.delay+local.delay,"until":route.until,"channel":route.channel}
	for actor in links:
		var row: Dictionary = links[actor]
		var old: Dictionary = current.get(actor,{})
		if old.get("term")==row.term:
			row.segment = old.segment
			row.since = old.since
		else:
			row.segment = Vault.identity()
			row.since = now
		row.ready = row.since+row.delay
		if row.until>now and (next<0 or row.until<next): next = row.until
	if current!=links:
		revision += 1
		changes.append({"at":now,"revision":revision,"links":links.duplicate(true)})
		current = links
	return {"links":current.duplicate(true),"revision":revision,"due":next}

func confirm(version: int) -> bool:
	if revision!=version: return false
	received = version
	return true

func capture() -> Dictionary:
	return {"links":current,"events":changes,"version":revision,"taken":received}

func restore(saved: Dictionary) -> bool:
	if not saved.get("links") is Dictionary or not saved.get("events") is Array or not saved.get("version") is int or not saved.get("taken") is int: return false
	current = saved.links
	changes = saved.events
	revision = saved.version
	received = saved.taken
	return revision==changes.size() and received<=revision and (current.is_empty() if changes.is_empty() else changes.back().links==current)

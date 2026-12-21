extends RefCounted
## E1 composition policy. Only game code grants purposes. Map data supplies no policy.
const Contract = preload("../world/contract.gd")
const Definitions = preload("definitions.gd")
const D2 = preload("../action/reservations.gd")
const E3 = preload("../action/occupancy.gd")
const E5 = preload("../equipment/equipment.gd")
var rules = Contract.new()
var policy := {}

func build(extensions: Dictionary) -> String:
	var spatial := ["kind", "present", "placement", "pose", "geometry", "members"]
	var local := ["kind", "present", "placement", "members"]
	var limits := ["body_limits", "stress_limits"]
	var physical := ["sound", "light", "vibration", "body"]
	policy = {
		"E1": {"propose": true, "read": local + ["environment"], "write": ["environment"]},
		"D1": {"read": ["identity", "duties", "reservation"], "write": ["duties"], "propose": true},
		"D2": {"read": local + ["capacity", "reservation", "identity", "duties", "passage"] + limits,
			"write": ["reservation", "capacity"], "propose": true},
		"E3": {"read": spatial + ["identity", "capacity", "reservation"] + limits,
			"write": ["placement", "pose"], "propose": true, "emit": physical, "deliver": ["D3", "C2", "D4"]},
		"E4": {"read": spatial + ["capacity", "mobility", "mass", "support", "passage", "functions", "stock", "hull"] + limits, "bounded": true},
		"E5": {"read": spatial + ["identity", "functions", "socket", "model", "skills", "stock", "service", "owner"] + limits,
			"write": ["placement", "geometry", "stock", "functions", "owner", "service"], "emit": physical,
			"propose": true, "relations": ["mounted", "carried"], "evidence": true, "deliver": ["D3", "D4"]},
		"B1": {"read": ["placement"], "propose": true, "receive": true, "emit": ["sound","light","vibration"], "deliver": ["B1"]},
		"B2": {"read": [], "personal": true, "senses": physical},
		"B3": {"read":[]},
		"G3": {"spatial": true, "read": spatial},
		"H1": {"relations": ["structure"], "read": []},
		"H2": {"write": ["geometry", "placement", "structure", "support", "passage"], "read": spatial + ["support", "passage", "structure", "parent_source", "mass"],
			"bounded": true, "evidence": true, "emit": physical, "propose": true,
			"deliver": ["D3", "D4", "E3", "E5", "H3", "H4"]},
		"H3": {"relations": ["component"], "write": ["geometry", "placement", "hull", "support", "passage"], "read": spatial + ["support", "passage", "hull", "functions", "socket"],
			"bounded": true, "evidence": true, "emit": physical, "propose": true, "deliver": ["D3", "D4"]},
		"H4": {"read": local + ["pose", "injuries", "body_limits"], "write": ["injuries", "body_limits"],
			"bounded": true, "evidence": true, "emit": physical, "propose": true, "deliver": ["C2", "D3", "D4"]},
		"C5": {"personal": true, "read": ["pose", "stress_limits", "body_limits"], "write": ["stress_limits"], "propose": true},
		"C2": {"read": ["identity", "skills", "duties", "present"], "write": ["skills"],
			"propose": true, "bounded": true, "evidence": true, "receive": true},
		"D3": {"read": local + ["structure", "hull", "functions"], "bounded": true, "receive": true, "evidence": true, "propose": true},
		"D4": {"read": ["identity", "present", "structure", "hull"], "bounded": true, "receive": true, "evidence": true, "propose": true}}
	policy.H2.collective = true
	policy.D1.read.append("body_limits")
	policy.D1.receive = true
	policy.H4.deliver.append_array(["D1","H4"])
	policy.E3.read.append_array(["skills","mass","carriers","stock","mobility"])
	policy.E3.write.append("carriers")
	policy.E3.deliver.append("E3")
	for emitter in ["E3","H3","E5"]:
		policy[emitter].deliver.append("H4")
	for receiver in policy.H2.deliver:
		policy[receiver].receive = true
	for role in ["E3","H3","E5"]:
		policy[role].contact_source = true
	for role in ["D2", "E3"]:
		policy[role].motion_receipts = true
	policy.E3.relations = ["occupant"]
	for role in ["E3", "E5", "H2", "H3"]:
		policy[role].spatial_writes = true
	var origins := Definitions.origins()
	for role in origins:
		policy[role].creation = origins[role]
	var entries := Definitions.declarations()
	entries.H4 = preload("../health/body.gd").declaration()
	entries.E4 = {"version": 3}
	entries.B1 = {"version": 3}
	entries.B3 = {"version":1}
	policy.B1.read.append_array(["identity","environment","body_limits","stress_limits"])
	policy.E5.read.append_array(["inscriptions","mass","mobility","hull"])
	policy.E5.write.append("inscriptions")
	entries.merge({"E3": E3.declaration(), "D2": D2.declaration(), "E5": E5.declaration()})
	entries.E3.fields.carriers = {"type":TYPE_ARRAY}
	entries.E3.fields.attention = {"type": TYPE_DICTIONARY}
	policy.E3.write.append("attention")
	policy.E3.read.append("attention")
	for role in policy:
		if policy[role].has("emit"):
			policy[role].personal_signals = ["body"]
		if not entries.has(role):
			entries[role] = {"version": 2}
	for role in extensions:
		if entries.has(role) or not extensions[role].has("policy"):
			return "duplicate_authority"
		policy[role] = extensions[role].policy
		entries[role] = extensions[role].declaration
	for producer in ["E3","E5","H3","H4","H5"]:
		if policy.has(producer):
			policy[producer].issue = true
			if producer in ["H3","H5"]:
				policy[producer].propose = true
				if not policy[producer].get_or_add("read",[]).has("kind"):
					policy[producer].read.append("kind")
			for receiver in ["E5","H4"]:
				if not policy[producer].get_or_add("deliver",[]).has(receiver):
					policy[producer].deliver.append(receiver)
	for role in entries:
		var issue: String = rules.declare(role, entries[role], policy)
		if not issue.is_empty():
			return role + "/" + issue
	return rules.freeze(policy)

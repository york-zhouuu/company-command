extends RefCounted
## D4. One draw per stable identity and opening, independent of processing order.
const OUTCOMES := ["returned","dead","returned","dead"]

static func draw(seed: String, person: String, version: int) -> int:
	var attempt := 0
	while true:
		var domain := JSON.stringify(["extraction",version,seed,person,attempt])
		var number := domain.sha256_text().left(8).hex_to_int()
		# Largest multiple of 10,000 below 2^32.
		if number<4294960000: return number%10000
		attempt += 1
	return -1

static func tier(evidence: Dictionary) -> String:
	if evidence.trapped: return "stranded"
	if not evidence.mobile: return "carried" if evidence.supported else "stranded"
	return "limited" if evidence.limited else "mobile"

static func classify(rule: Dictionary, id: String, evidence: Dictionary) -> Dictionary:
	if not evidence.alive: return {"outcome":"dead","basis":"actual"}
	if evidence.received: return {"outcome":"returned","basis":"received"}
	if evidence.takeover: return {"outcome":"returned","basis":"takeover"}
	if evidence.inside: return {"outcome":"returned","basis":"zone"}
	var band := tier(evidence)
	var value := draw(rule.seed,id,rule.version)
	var limit := 0
	for column in OUTCOMES.size():
		limit += rule.weights[band][column]
		if value<limit:
			var delayed: bool = column>=2 and not rule.final
			return {"outcome":"missing" if delayed else OUTCOMES[column],"basis":"estimated",
				"draw":value,"band":band,"version":rule.version,"resolved":OUTCOMES[column]}
	return {"error":"invalid_extraction_weights"}

static func reveal(parent: Dictionary, expected: Array) -> Dictionary:
	var batch: Dictionary = parent.get("pending",{})
	if batch.size()!=expected.size() or not batch.has_all(expected): return {"error":"missing_prior_disposition"}
	var result := {}
	for id in expected:
		var record = batch[id]
		if not record is Dictionary or not record.get("conditions") is Dictionary or not record.get("decision") is Dictionary:
			return {"error":"missing_prior_evidence"}
		var item: Dictionary = record.decision
		var facts: Dictionary = record.conditions
		if not facts.has_all(["alive","takeover","received","inside","trapped","mobile","supported","limited"]):
			return {"error":"missing_prior_condition"}
		for value in facts.values():
			if not value is bool: return {"error":"invalid_prior_condition"}
		if not facts.alive or facts.takeover or facts.inside or facts.received: return {"error":"invalid_prior_suspension"}
		if item.get("version")!=1 or item.get("outcome")!="missing" or item.get("basis")!="estimated":
			return {"error":"invalid_prior_disposition"}
		if not item.get("draw") is int or item.draw<0 or item.draw>=10000 or item.get("band")!=tier(facts):
			return {"error":"invalid_prior_tier"}
		var weights: Array = preload("../resources/extraction_catalog.gd").WEIGHTS[item.version][item.band]
		var threshold: int = weights[0]+weights[1]
		if item.draw<threshold or item.get("resolved")!=("returned" if item.draw<threshold+weights[2] else "dead"):
			return {"error":"different_prior_disposition"}
		result[id] = item.resolved
	return {"news":result}

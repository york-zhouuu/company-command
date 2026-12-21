extends "../runtime/work.gd"

func withdraw(id: String, subject: String, at: int, cause: int) -> Dictionary:
	return submit(id, at, {"subject": subject, "cause": cause})

func environment(id: String, terrain: String, conditions: Dictionary, at: int, previous := 0) -> Dictionary:
	for key in ["noise", "brightness", "extinction", "radius", "contact_height"]:
		if conditions.has(key):
			var value = conditions[key]
			if not (value is int or value is float) or not is_finite(value) or value < 0:
				return {"status": "invalid_environment"}
	return submit(id, at, {"subject": terrain, "environment": conditions}, previous)

func prepare(job: Dictionary, _at: int) -> Dictionary:
	if job.data.has("environment"):
		var shift = facts.begin(job.id, job.data.subject, "environment", facts.cursor(), str(job.generation))
		if shift.read(job.data.subject, ["kind"]).get("kind") != "terrain":
			return reject("invalid_region")
		shift.set_fact(job.data.subject, "environment", job.data.environment)
		return {"group": shift}
	var change = facts.begin(job.id, job.data.subject, "retire", basis(job))
	change.cause(job.data.cause)
	change.retire(job.data.subject)
	return {"group": change}

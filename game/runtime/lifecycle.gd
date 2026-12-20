extends "work.gd"

func withdraw(id: String, subject: String, at: int, cause: int) -> Dictionary:
	return submit(id, at, {"subject": subject, "cause": cause})

func prepare(job: Dictionary, _at: int) -> Dictionary:
	var change = facts.begin(job.id, job.data.subject, "retire", basis(job))
	change.cause(job.data.cause)
	change.retire(job.data.subject)
	return {"group": change}

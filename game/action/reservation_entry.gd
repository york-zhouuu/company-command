extends "../runtime/participant.gd"
const S = preload("../world/schema.gd")

func manifest() -> Dictionary:
	return {"id":"D2","after":["D1","E4"],
		"needs":["E2.read","D1.reserve","E4.assessment"],
		"schema":schema,
		"give":{"wait":[["D1"],wait_here],
			"feedback":[["B2"],feedback],
			"movement":[["E3"],movement],
			"media":[["B1","E3"],media],
			"resources":[["E3"],resources],
			"assistance":[["E3"],assistance],
			"invalidate":[["H3"],invalidator]}}

const Reservations = preload("reservations.gd")

func mount(_content: Dictionary) -> String:
	parts.D2 = Reservations.new(take("D1.reserve"))
	parts.D2.bind(take("E2.read",[{}]),queue.bind("D2",parts.D2))
	return ""

func ready() -> String:
	parts.D2.bind_assessment(take("E4.assessment"))
	return ""

func wait_here(actor: String,action: String,vote: Dictionary) -> String:
	return parts.D2.wait_here(actor,action,vote)

func feedback():
	return parts.D2.feedback

func movement(released: Callable) -> Dictionary:
	return parts.D2.movement(released)

func media(owner: String):
	return parts.D2.media_for(owner)

func resources() -> Dictionary:
	return parts.D2.resources()

func assistance() -> Dictionary:
	return parts.D2.assistance()

func invalidator() -> Callable:
	return parts.D2.invalidate

func schema() -> Dictionary:
	return S.grant(Reservations.declaration(),{"read":S.LOCAL+S.LIMITS+["capacity","reservation","identity","duties","passage","hull"],
		"write":["reservation","capacity"],"propose":true,"motion_receipts":true})

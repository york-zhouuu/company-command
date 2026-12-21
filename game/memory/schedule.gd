extends RefCounted
## A single alarm at the earliest dependent deadline. Advancing the clock
## does not by itself publish a person's knowledge.
var channel
var point: Callable
var alarm := ""
var fault := ""
var phase := "preparing"
var settled_cut := []
var round_id := -1

func time() -> int:
	return point.call().at

func wake(at: int) -> void:
	if phase != "running" or at < 0:
		return
	if alarm == "": alarm = "deadline"
	var ticket: Dictionary = channel.earlier(alarm,maxi(time(),at),{"deadline":true})
	if ticket.status != "scheduled":
		fault = "B3/" + ticket.status

func prepare(_job: Dictionary, _at: int) -> Dictionary:
	return {"result":{"status":"elapsed"}}

func settled(job: Dictionary, _reply: Dictionary) -> void:
	if job.id == alarm:
		alarm = ""

func collect() -> void:
	if settled_cut.is_empty():
		wake(time())

func capture() -> Dictionary:
	return {"cut":settled_cut,"round":round_id,"alarm":alarm}

func restore(data: Dictionary) -> bool:
	if not data.get("cut") is Array or not data.get("alarm") is String or not data.get("round") is int:
		return false
	settled_cut = data.cut
	round_id = data.round
	alarm = data.alarm
	return alarm == "" or channel.result(alarm).status == "pending"

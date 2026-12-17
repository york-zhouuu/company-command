extends RefCounted
## D2. Single-owner reservation for one physical seat. All mutations run
## synchronously on the simulation thread, without notifications in between.
var _token := {}
var _seat: String
var _rev := 0

func _init(seat: String) -> void:
	_seat = seat

func current() -> Dictionary:
	return _token.duplicate(true)

func reserve(world, holder: String) -> Dictionary:
	if not _token.is_empty() or world.read(_seat, ["occupant"]).occupant != "":
		return {}
	_rev += 1
	_token = {"run":world.run, "rev":_rev, "holder":holder,
		"basis":world.basis({_seat:["occupant"]})}
	return current()

# Only called for a mutually agreed, transferable personal reservation.
func transfer(world, ticket: Dictionary, recipient: String) -> Dictionary:
	if not _valid(world, ticket):
		return {}
	_rev += 1
	_token.rev = _rev
	_token.holder = recipient
	return current()

func _valid(world, ticket: Dictionary) -> bool:
	return not ticket.is_empty() and ticket == _token and ticket.run == world.run \
		and ticket.basis == world.basis({_seat:["occupant"]})

func release(world, ticket: Dictionary) -> bool:
	if not _valid(world, ticket):
		return false
	_token.clear()
	return true

func board(world, ticket: Dictionary) -> bool:
	if not _valid(world, ticket):
		return false
	var seat = world.read(_seat, ["x","y"])
	var write := {_seat:{"occupant":ticket.holder},
		ticket.holder:{"seat":_seat, "x":seat.x, "y":seat.y}}
	if world.commit(ticket.run, world.now, "seat/%s/%d" % [_seat,_rev],
			"board/" + ticket.holder, write, ticket.basis) != "applied":
		return false
	_token.clear()
	return true

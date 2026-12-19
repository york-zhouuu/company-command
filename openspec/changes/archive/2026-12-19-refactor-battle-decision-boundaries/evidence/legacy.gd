extends SceneTree
# In an isolated copy of game/, with the preserved v1.save in that copy.
const Battle=preload("res://bridges/battle.gd")
const Parts=preload("res://assembly.gd")
const Slot=preload("res://core/slot.gd")
func _initialize():
	var old=Slot.new("res://v1.save")
	var data=old.load_data()
	assert(not data.is_empty())
	print("saved at ",data.clock.now," keys ",data.keys())
	assert(Battle.load_game(Parts.new(),data,0)==null)
	assert(old.load_data()==data)
	print("PASS preserved v1 rejected without change")
	quit()

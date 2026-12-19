extends SceneTree
const Parts=preload("res://assembly.gd")
const Battle=preload("res://bridges/battle.gd")
const Field=Battle.Field
const Drills=Battle.Drills
const Channels=Battle.Channels
const END=Field.END
var file
var samples:=[]
func start(index:int,mods:Dictionary={},parts=Parts.new()):
	parts.exercise=Drills.configure(Channels.setup(0),index)
	parts.exercise.merge(mods,true)
	parts.on_choice=func(d):
		if d.kind in ["order","route","command","assume","delegate_task"]: samples.append(d)
	var game=Battle.new(parts)
	game.session.begin(0)
	return game

func step(game,at:int):
	game.pump(game.session.run,at)
	assert(game.session.clock.now==at)

func recover(game,parts=Parts.new()):
	var s=game.session
	var now:int=s.clock.now
	s.pause(s.run)
	var data:Dictionary=game.save()
	var restored=Battle.load_game(parts,data,now)
	assert(restored!=null)
	restored.pump(restored.session.run,now+4000000)
	assert(restored.session.clock.now==now)
	restored.session.resume(restored.session.run,now)
	return restored

func record(game,label:String,extra:Dictionary={}) -> Dictionary:
	step(game,END)
	var v:Dictionary=game.review(END)
	assert(v.result.down.min()>0 and v.losses.all(func(e):return not e.by.is_empty()))
	var row={"case":label,"outcome":v.result,"losses":v.losses,"actions":v.timeline,
		"reports":v.reports,"orders":game.orders,"detail":extra}
	var target:=OS.get_environment("BRIDGE_EVIDENCE")
	if not target.is_empty():
		if file==null: file=FileAccess.open(target.path_join(get_script().resource_path.get_file().get_basename()+".jsonl"),FileAccess.WRITE)
		file.store_line(JSON.stringify(row))
		file.flush()
	print(label," held=",v.result.held," down=",v.result.down," events=",v.timeline.size())
	return row

func phases(row:Dictionary,id:String) -> Array:
	return row.actions.filter(func(e):return e.who==id).map(func(e):return e.phase)

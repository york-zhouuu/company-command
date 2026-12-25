extends Control
## G2 owns frame delivery, the neutral shell and scoped render surfaces.
signal interrupted(stop_clock: bool, sleeping: bool)
signal close_requested
signal mounted(generation: int, region: Control)
signal withdrawn(generation: int)
signal draw_opportunity(generation: int, region: Control, paused: bool)
var _workspace = preload("workspace.gd").new()
var library = preload("../resources/client_library.gd").new()
var controls = preload("input.gd").new()
var _views := {}
var _current := ""
var _generation := 0
var _hidden := false
var _sleeping := false
var _active := true
var _menu: Control
var _source := Callable()
var _read_device := Callable()
var _device := {}
var _clock := Callable()
var _closing := false

func _ready() -> void:
	get_tree().auto_accept_quit = false
	add_child(controls)
	controls.configure(library)
	_workspace.begin()
	_menu = Control.new()
	add_child(_menu)
	_menu.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_menu.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_clock = Time.get_ticks_usec
	_source = Battle.bind_client(self)
	_read_device = Battle.device_reader(self)
	if not _source.is_valid(): return
	start_menu(_menu)

func start_menu(_plane: Control) -> void: pass

func _notification(what: int) -> void:
	if not is_node_ready() or _closing: return
	match what:
		NOTIFICATION_APPLICATION_FOCUS_OUT:
			_active = false
			controls.focus(false)
			interrupted.emit(not controls.background,_sleeping)
		NOTIFICATION_APPLICATION_FOCUS_IN:
			_active = true
			controls.focus(not _sleeping)
		NOTIFICATION_APPLICATION_PAUSED: _power(true)
		NOTIFICATION_APPLICATION_RESUMED: _power(false)
		NOTIFICATION_WM_CLOSE_REQUEST,NOTIFICATION_WM_GO_BACK_REQUEST:
			if _active and not _sleeping: close_requested.emit()

func _power(down: bool) -> void:
	_sleeping = down
	controls.focus(false)
	interrupted.emit(true,down)
	if not down: controls.focus(_active)

func power_issue() -> String:
	if _workspace.failure: return "power_notifications_unavailable"
	return "" if _workspace.available and not _sleeping else "power_pending"

func _process(_delta: float) -> void:
	if _closing or not _source.is_valid(): return
	for note in _workspace.poll():
		if note=="S": _power(true)
		elif note=="W" or note=="!": _power(false)
	library.retire()
	if _sleeping: return
	if not _hidden and _current!="" and not ready_for(_current):
		conceal()
		interrupted.emit(true,false)
	var result: Dictionary = _source.call(Engine.get_process_frames(),_clock)
	var summary: Dictionary = _read_device.call(_current) if result.get("phase") in ["running","paused"] else {}
	if _device!=summary: _device = summary
	if not _hidden and not _current.is_empty() and ready_for(_current):
		draw_opportunity.emit(_generation,_views[_current].node,result.get("phase")!="running")
	update_menu(result)

func update_menu(_report: Dictionary) -> void: pass

func prepare(run: String, binding: Dictionary, synchronous: bool) -> String:
	if not _views.has(run):
		var issue: String = library.request(run,binding,synchronous)
		if issue!="": return issue
		var plane := Control.new()
		plane.mouse_filter = Control.MOUSE_FILTER_IGNORE
		plane.visible = false
		add_child(plane)
		move_child(plane,0)
		plane.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		_views[run] = {"node":plane,"index":0,"done":false,"layers":[]}
	var view: Dictionary = _views[run]
	if not _intact(view): return "missing_scene_version"
	var remaining: int = library.BATCH
	var batch := 4
	while not view.done and (synchronous or batch>0):
		var part: Dictionary = library.portion(run,view.index)
		if part.has("error"): return part.error
		if part.has("waiting"): return "preparing" if not synchronous else "resource_unavailable"
		if part.has("done"):
			view.done = true
			view.skipped = part.skipped
			break
		if not part.has("skip"):
			if not synchronous and part.bytes>remaining: break
			var layer := TextureRect.new()
			layer.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
			layer.texture = part.texture
			view.node.add_child(layer)
			layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
			layer.set_meta("order",part.order)
			var index := 0
			for previous in view.layers:
				if previous.get_meta("order")<part.order: index += 1
			view.node.move_child(layer,index)
			view.layers.append(layer)
			remaining -= part.bytes
		view.index += 1
		batch -= 1
	return "" if view.done else "preparing"

func ready_for(run: String) -> bool:
	var view: Dictionary = _views.get(run,{})
	return view.get("done",false) and _intact(view)

func _intact(view: Dictionary) -> bool:
	if not is_instance_valid(view.node) or not view.node.is_inside_tree(): return false
	for layer in view.layers:
		if not is_instance_valid(layer) or layer.get_parent()!=view.node or layer.texture==null: return false
	return true

func conceal() -> void:
	if _hidden: return
	_hidden = true
	controls.release_surface(_menu)
	_device = {}
	if _current!="":
		if _views.has(_current) and is_instance_valid(_views[_current].node): _views[_current].node.hide()
		withdrawn.emit(_generation)

func show_run(run: String) -> void:
	_current = run
	_generation += 1
	_hidden = not ready_for(run)
	if not _hidden:
		_views[run].node.show()
		mounted.emit(_generation,_views[run].node)

func discard(run: String) -> void:
	if run==_current:
		conceal()
		_current = ""
	if not _views.has(run): return
	var view: Dictionary = _views[run]
	_views.erase(run)
	if is_instance_valid(view.node): view.node.free()
	for layer in view.layers:
		if is_instance_valid(layer): layer.free()
	library.release(run)

func _exit_tree() -> void:
	_closing = true
	_workspace.close()
	for run in _views.keys(): discard(run)
	Battle.unbind_client(self)

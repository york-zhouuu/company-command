extends Node
## G1. One registration per action on the front page. No gameplay data here.
signal feedback(ticket: int, response: Dictionary)
const DEFAULTS := {"back":KEY_ESCAPE,"settings":KEY_F2,"records":KEY_F3,"save":KEY_F5}
var keys := DEFAULTS.duplicate()
var background := false
var notice := ""
var _library
var _surface: Control
var _layout := []
var _scope := 0
var _serial := 0
var _bindings := {}
var _holds := {}
var _fingers := {}
var _pending := {}
var _capture := Callable()
var _focused := true
var _device := Callable()
var _policy := Callable()

func bind_device(read: Callable, change: Callable) -> void:
	_device = read
	_policy = change

func status() -> Dictionary:
	return _device.call() if _device.is_valid() else {}

func permission(backend: String, purpose: String, enable: bool) -> Dictionary:
	if not _policy.is_valid() or not _live(): return {"status":"obsolete"}
	return _policy.call(backend,purpose,enable)

func configure(library) -> void:
	_library = library
	var saved: Dictionary = library.preferences()
	if saved.is_empty(): return
	notice = "偏好无法读取，已使用默认设置。原文件未改动。"
	if saved.get("version",0) not in [0,1] or not saved.get("keys") is Dictionary or not saved.get("background",false) is bool: return
	var loaded := DEFAULTS.duplicate()
	for action in loaded:
		if saved["keys"].has(action):
			loaded[action] = saved["keys"][action]
	if conflict(loaded)!="": return
	keys = loaded
	background = saved.get("background",false)
	notice = ""

func conflict(draft: Dictionary) -> String:
	var seen := {}
	for action in DEFAULTS:
		var code = draft.get(action)
		if not code is int or code<=0 or code in [KEY_CTRL,KEY_ALT,KEY_SHIFT,KEY_META,KEY_UNKNOWN] or OS.get_keycode_string(code)=="": return action
		if seen.has(code): return seen[code]
		seen[code] = action
	return ""

func save_settings(draft: Dictionary, keep_running: bool) -> String:
	if draft.size()!=DEFAULTS.size() or conflict(draft)!="": return "按键冲突或缺少返回键"
	if _library.save_preferences({"version":1,"keys":draft,"background":keep_running})!=OK:
		return "偏好未保存，保留原设置"
	cancel()
	keys = draft.duplicate()
	background = keep_running
	notice = ""
	return "已保存本机设置"

func enter(surface: Control) -> int:
	_scope += 1
	bind_device(Callable(),Callable())
	cancel()
	for action in _bindings.keys():
		unregister(action,_bindings[action].registration)
	_pending.clear()
	_surface = surface
	_layout = _geometry()
	return _scope

func release_surface(menu: Control) -> void:
	if _surface!=menu: enter(menu)
	else: cancel()

func focus(active: bool) -> void:
	_focused = active
	if not active: cancel()

func capture_key(receive: Callable) -> void:
	cancel()
	_capture = receive

func register(scope: int, action: String, receive: Callable, revoke := Callable(), continuous := false, key := 0) -> Callable:
	if scope!=_scope or not receive.is_valid() or _bindings.has(action): return Callable()
	if action=="zoom" and not continuous: return Callable()
	if continuous and not revoke.is_valid(): return Callable()
	var code: int = keys.get(action,key)
	if code!=0:
		for item in _bindings.values():
			if item.code==code: return Callable()
	_serial += 1
	_bindings[action] = {"code":code,"receive":receive,"revoke":revoke,"continuous":continuous,"registration":_serial}
	return _submit.bind(action,_serial)

func release(submission: Callable) -> void:
	if submission.get_object()!=self: return
	var args := submission.get_bound_arguments()
	if args.size()==2: unregister(args[0],args[1])

func unregister(action: String, registration: int) -> void:
	if _bindings.get(action,{}).get("registration")!=registration: return
	var item: Dictionary = _bindings[action]
	_bindings.erase(action)
	if action in ["touch","zoom"]: cancel()
	for pointer in _holds.keys():
		if _holds[pointer].action==action: _drop(pointer)
	for ticket in _pending.keys():
		if _pending[ticket]==action:
			_pending.erase(ticket)
			if item.revoke.is_valid(): item.revoke.call(ticket)

func _live() -> bool:
	return _focused and is_instance_valid(_surface) and _surface.is_visible_in_tree() and _surface.get_window().has_focus()

func _submit(value: Dictionary, action: String, registration: int) -> void:
	var item: Dictionary = _bindings.get(action,{})
	if not _live() or item.get("registration")!=registration or _pending.values().has(action) or not item.receive.is_valid(): return
	_serial += 1
	var ticket := _serial
	_pending[ticket] = action
	var reply = item.receive.call(ticket,value)
	if reply is Dictionary: answer(ticket,reply)

func answer(ticket: int, response: Dictionary) -> void:
	if not _pending.has(ticket): return
	if response.get("status") not in ["pending","accepted"]: _pending.erase(ticket)
	feedback.emit(ticket,response)

func _drop(pointer: String) -> void:
	var hold: Dictionary = _holds[pointer]
	_holds.erase(pointer)
	if hold.cancel.is_valid(): hold.cancel.call(hold.ticket)

func cancel() -> void:
	_capture = Callable()
	_fingers.clear()
	for pointer in _holds.keys():
		if _holds.has(pointer): _drop(pointer)

func _notification(what: int) -> void:
	if what==NOTIFICATION_WM_WINDOW_FOCUS_OUT: cancel()

func _ready() -> void:
	Input.joy_connection_changed.connect(func(_device,connected):
		if not connected: cancel())
	get_viewport().size_changed.connect(cancel)

func _geometry() -> Array:
	var shape := []
	var region := _surface
	while is_instance_valid(region) and region.is_inside_tree():
		if region==_surface or region.clip_contents:
			shape.append([region.get_global_transform_with_canvas(),region.size,region.is_visible_in_tree()])
		region = region.get_parent_control()
	return shape

func _sync_layout() -> void:
	var latest := _geometry()
	if _layout!=latest:
		_layout = latest
		cancel()

func _process(_delta: float) -> void:
	if not _holds.is_empty() or not _fingers.is_empty(): _sync_layout()

func _position(point: Vector2):
	if not _live(): return null
	var transform := _surface.get_global_transform_with_canvas()
	if is_zero_approx(transform.determinant()): return null
	var local := transform.affine_inverse()*point
	if not Rect2(Vector2.ZERO,_surface.size).has_point(local): return null
	var parent := _surface.get_parent_control()
	while parent!=null:
		if parent.clip_contents and not Rect2(Vector2.ZERO,parent.size).has_point(parent.get_global_transform_with_canvas().affine_inverse()*point): return null
		parent = parent.get_parent_control()
	return local

func _gesture(pointer: String, action: String, stage: String, data: Dictionary) -> bool:
	if stage=="begin":
		var item: Dictionary = _bindings.get(action,{})
		if item.is_empty() or _holds.has(pointer): return false
		if not item.continuous:
			_submit(data,action,item.registration)
			return true
		_serial += 1
		_holds[pointer] = {"ticket":_serial,"action":action,"receive":item.receive,"cancel":item.revoke,"last":data}
	if not _holds.has(pointer): return false
	var hold: Dictionary = _holds[pointer]
	if stage=="end": _holds.erase(pointer)
	if data.has("position") and hold.last.has("position"):
		data.delta = data.position-hold.last.position
	hold.last = data
	data.stage = stage
	if hold.receive.is_valid():
		var result = hold.receive.call(hold.ticket,data)
		if result is Dictionary and result.get("status")=="refused" and _holds.has(pointer): _drop(pointer)
	return true

func _device_key(event: InputEvent) -> String:
	if event.device==InputEvent.DEVICE_ID_EMULATION or not event is InputEventFromWindow or not _live(): return ""
	if event.window_id!=_surface.get_window().get_window_id(): return ""
	return str(event.window_id)+"/"+str(event.device)+"/"

func _cancel_pointer(pointer: String) -> void:
	if _holds.has(pointer): _drop(pointer)

func _finger(device: String, event, pos) -> bool:
	var pointer := device+"t"+str(event.index)
	var pair := device+"pair"
	if pos==null or (event is InputEventScreenTouch and event.canceled):
		_expire(pointer,_serial)
		return false
	if event is InputEventScreenTouch and event.pressed:
		if not _bindings.has("touch") and not _bindings.has("zoom"): return false
		_serial += 1
		var others := _fingers.keys().filter(func(k): return k.begins_with(device))
		if _bindings.has("zoom") and (others.size()>1 or (others.size()==1 and _fingers[others[0]].paired)): return true
		_fingers[pointer] = {"pos":pos,"ticket":_serial,"paired":false}
		if not others.is_empty() and _bindings.has("zoom") and _bindings.zoom.continuous:
			_fingers[pointer].paired = true
			var other: String = others.front()
			_fingers[other].paired = true
			_cancel_pointer(other)
			_gesture(pair,"zoom","begin",{"position":pos.lerp(_fingers[other].pos,0.5),"zoom":0.0})
		elif _bindings.get("touch",{}).get("continuous",false):
			_gesture(pointer,"touch","begin",{"position":pos})
		return true
	if not _fingers.has(pointer): return false
	var finger: Dictionary = _fingers[pointer]
	var released: bool = event is InputEventScreenTouch
	if released: _fingers.erase(pointer)
	if finger.paired:
		if released: _gesture(pair,"zoom","end",{})
		elif _holds.has(pair):
			for other in _fingers:
				if other==pointer or not other.begins_with(device): continue
				var origin: Vector2 = _fingers[other].pos
				_gesture(pair,"zoom","change",{"position":pos.lerp(origin,0.5),"zoom":pos.distance_to(origin)-finger.pos.distance_to(origin)})
				break
	elif _holds.has(pointer): _gesture(pointer,"touch","end" if released else "change",{"position":pos})
	elif released and _bindings.has("touch") and not _bindings.touch.continuous:
		_submit({"position":pos},"touch",_bindings.touch.registration)
	finger.pos = pos
	return true

func _input(event: InputEvent) -> void:
	if _holds.is_empty() and _fingers.is_empty(): return
	var prefix := _device_key(event)
	if prefix=="": return
	if event is InputEventKey and not event.pressed: _expire.call_deferred(prefix+"k"+str(event.keycode),_serial)
	if event is InputEventMouseButton and not event.pressed: _expire.call_deferred(prefix+"m"+str(event.button_index),_serial)
	if event is InputEventScreenTouch and not event.pressed: _expire.call_deferred(prefix+"t"+str(event.index),_serial)

func _expire(pointer: String, last: int) -> void:
	if _fingers.has(pointer) and _fingers[pointer].ticket<=last:
		_fingers.erase(pointer)
		_cancel_pointer(pointer.get_slice("t",0)+"pair")
	if _holds.has(pointer) and _holds[pointer].ticket<=last: _drop(pointer)

func _unhandled_input(event: InputEvent) -> void:
	_sync_layout()
	var prefix := _device_key(event)
	if prefix=="": return
	var owner := get_viewport().gui_get_focus_owner()
	if owner is LineEdit or owner is TextEdit or get_viewport().gui_get_drag_data()!=null: return
	var taken := false
	if event is InputEventKey:
		if event.echo or event.ctrl_pressed or event.meta_pressed or event.alt_pressed or event.keycode in [KEY_CTRL,KEY_ALT,KEY_SHIFT,KEY_META]: return
		if _capture.is_valid() and event.pressed:
			var handler := _capture
			_capture = Callable()
			handler.call(event.keycode)
			taken = true
		else:
			for action in _bindings:
				if _bindings[action].code==event.keycode and event.keycode!=0:
					taken = _gesture(prefix+"k"+str(event.keycode),action,"begin" if event.pressed else "end",{})
					break
	elif event is InputEventScreenTouch or event is InputEventScreenDrag:
		taken = _finger(prefix,event,_position(event.position))
	elif event is InputEventMouse or event is InputEventGesture:
		var pos = _position(event.position)
		if pos==null:
			for button in ["m1","m2"]: _cancel_pointer(prefix+button)
			return
		var data := {"position":pos}
		if event is InputEventMouseButton:
			if event.button_index in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN] and event.pressed:
				data.zoom = event.factor*(1 if event.button_index==MOUSE_BUTTON_WHEEL_UP else -1)
				taken = _gesture(prefix+"wheel","zoom","begin",data)
				_gesture(prefix+"wheel","zoom","end",data)
			elif event.button_index in [MOUSE_BUTTON_LEFT,MOUSE_BUTTON_RIGHT]:
				taken = _gesture(prefix+"m"+str(event.button_index),"point" if event.button_index==MOUSE_BUTTON_LEFT else "drag","begin" if event.pressed else "end",data)
		elif event is InputEventMouseMotion:
			for button in ["m1","m2"]:
				if _holds.has(prefix+button): taken = _gesture(prefix+button,"","change",data)
		elif event is InputEventMagnifyGesture:
			data.zoom = event.factor-1.0
			taken = _gesture(prefix+"pinch","zoom","begin",data)
			_gesture(prefix+"pinch","zoom","end",data)
	if taken: get_viewport().set_input_as_handled()

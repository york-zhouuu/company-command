extends RefCounted
## macOS AppKit notifies a resident observer. Only lifecycle bytes cross the pipe.
const OBSERVER := """
ObjC.import('AppKit')
ObjC.import('stdlib')
ObjC.bindFunction('getppid', ['int', []])
const parent = $.getppid()
const out = $.NSFileHandle.fileHandleWithStandardOutput
function emit(c) { out.writeData($(c).dataUsingEncoding($.NSUTF8StringEncoding)) }
ObjC.registerSubclass({
    name: 'CompanyPowerObserver',
    methods: {
        'sleepNote:': { types: ['void',['id']], implementation: function(note) { emit('S') } },
        'wakeNote:': { types: ['void',['id']], implementation: function(note) { emit('W') } }
    }
})
const center = $.NSWorkspace.sharedWorkspace.notificationCenter
const observer = $.CompanyPowerObserver.alloc.init
center.addObserverSelectorNameObject(observer,'sleepNote:',$.NSWorkspaceWillSleepNotification,null)
center.addObserverSelectorNameObject(observer,'wakeNote:',$.NSWorkspaceDidWakeNotification,null)
emit('R')
while (parent !== 1 && $.getppid() === parent) {
    $.NSRunLoop.currentRunLoop.runUntilDate($.NSDate.dateWithTimeIntervalSinceNow(1))
}
center.removeObserver(observer)
"""
var _process := {}
var available := false
var failure := false

func begin() -> void:
	if OS.get_name()!="macOS":
		available = true
		return
	_process = OS.execute_with_pipe("/usr/bin/osascript",["-l","JavaScript","-e",OBSERVER],false)
	failure = _process.is_empty()

func poll() -> String:
	if _process.is_empty(): return ""
	if not OS.is_process_running(_process.pid):
		close()
		failure = true
		return "!"
	var size := mini(256,_process.stdio.get_length())
	if size<=0: return ""
	var notes: String = _process.stdio.get_buffer(size).get_string_from_ascii()
	if notes.contains("R"): available = true
	return notes

func close() -> void:
	available = false
	if _process.is_empty(): return
	if OS.is_process_running(_process.pid): OS.kill(_process.pid)
	_process.stdio.close()
	_process.stderr.close()
	_process.clear()

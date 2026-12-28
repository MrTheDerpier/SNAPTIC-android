class_name PhonePower
extends Node
## Android only. Tells the phone how long each frame's work takes and how long it should take, so
## it can raise its clock speed when the game falls behind (Android's performance hints).
## Also reads the reasons a phone may have for slowing down. Everything here is optional: a phone
## that does not support part of it just leaves that part out.

## The processor and the graphics chip mostly take turns, so each gets half of a 60 fps frame.
const TARGET_NSEC: int = 8000000
const STATUS_INTERVAL_MSEC: int = 5000
const HEAT: Array[String] = ["none", "light", "moderate", "severe", "critical", "emergency", "shutdown"]

## Shown on the meter.
static var status: String = "phone: no information"

var _power: Object
var _session: Object
var _hints: String = "unsupported"
var _update_nsec: int = 0
var _start: int = 0
var _last_report: int = 0
var _next_status: int = 0


func _ready() -> void :
	process_mode = PROCESS_MODE_ALWAYS
	process_priority = -2000000
	process_physics_priority = -2000000
	if not OS.has_feature("android"):
		set_process(false)
		set_physics_process(false)
		return
	_connect_to_phone()
	RenderingServer.frame_pre_draw.connect(_on_frame_pre_draw)


func _connect_to_phone() -> void :
	var runtime: Object = Engine.get_singleton("AndroidRuntime") if Engine.has_singleton("AndroidRuntime") else null
	var context: Object = runtime.getApplicationContext() if runtime else null
	if not context:
		return
	_power = context.getSystemService("power")

	var process: Object = JavaClassWrapper.wrap("android.os.Process")
	var hints: Object = context.getSystemService("performance_hint")
	if not hints or not process:
		return
	var rate: Variant = hints.getPreferredUpdateRateNanos()
	if not rate is int or rate <= 0:
		return
	_update_nsec = rate
	_session = hints.createHintSession(PackedInt32Array([process.myTid()]), TARGET_NSEC)
	_hints = "on" if _session else "refused"


func _physics_process(_delta: float) -> void :
	_mark_start()


func _process(_delta: float) -> void :
	_mark_start()
	if Time.get_ticks_msec() >= _next_status:
		_next_status = Time.get_ticks_msec() + STATUS_INTERVAL_MSEC
		_update_status()


func _mark_start() -> void :
	if _start == 0:
		_start = Time.get_ticks_usec()


func _on_frame_pre_draw() -> void :
	var now: int = Time.get_ticks_usec()
	var work: int = now - _start + int(RenderingServer.get_frame_setup_time_cpu() * 1000.0)
	var started: bool = _start > 0
	_start = 0
	if _session and started and (now - _last_report) * 1000 >= _update_nsec:
		_last_report = now
		_session.reportActualWorkDuration(maxi(work, 1) * 1000)


func _update_status() -> void :
	var heat: Variant = _power.getCurrentThermalStatus() if _power else null
	var saving: Variant = _power.isPowerSaveMode() if _power else null
	status = "phone: speed hints %s   heat limit %s   power saving %s" % [_hints, 
		HEAT[clampi(heat, 0, HEAT.size() - 1)] if heat is int else "?", 
		# Java booleans arrive as numbers.
		("ON" if saving else "off") if saving != null else "?"]

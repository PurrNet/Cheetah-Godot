## The match's own clock, the same on every machine:
##   Match.time_scale = 0.0          # pauses the match (0 to 1; set in simulated code)
##   var step := Match.delta_time    # the tick's length, scaled by Match.time_scale
##   var now := Match.time           # the match's scaled time in seconds
##   var tick := Match.tick          # the current tick number
class_name Match
extends Object

static var _scaled := false
static var _delta_time := 0.0
static var _time := 0.0
static var _fixed_time := 0.0

## The match's time scale (0 pauses, 1 is full speed). Simulated code sets it; this machine's code reads it.
static var time_scale: float = 1.0


static func _reset() -> void:
	_scaled = false
	time_scale = 1.0
	_delta_time = 0.0
	_time = 0.0
	_fixed_time = 0.0


static func _runner() -> PurrRunner:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null("Purr") as PurrRunner if tree else null


static func _tick_dt() -> float:
	var runner := _runner()
	var rate := 0
	if runner:
		if runner.tick_rate > 0:
			rate = runner.tick_rate
		elif runner.schema and runner.schema.tick_rate > 0:
			rate = runner.schema.tick_rate
	if rate <= 0:
		rate = Engine.physics_ticks_per_second
	return 1.0 / float(rate) if rate > 0 else 1.0 / 60.0


## The tick's length in seconds, scaled by `Match.time_scale`.
static var delta_time: float:
	get:
		return _delta_time if _scaled else _tick_dt() * time_scale

## The length of a tick (and fixed step) in seconds, whatever `Match.time_scale` is.
static var fixed_delta_time: float:
	get:
		return _tick_dt()

## The match's time in seconds since it started, scaled by `Match.time_scale`.
static var time: float:
	get:
		return _time if _scaled else float(tick) * _tick_dt()

## The match's time at the last fixed step in seconds.
static var fixed_time: float:
	get:
		return _fixed_time if _scaled else float(tick) * _tick_dt()

## The tick's unscaled length in seconds, in a match that sets `Match.time_scale`.
static var unscaled_delta_time: float:
	get:
		return _tick_dt()

## The match's unscaled time in seconds since it started, in a match that sets `Match.time_scale`.
static var unscaled_time: float:
	get:
		return float(tick) * _tick_dt()

## The match's current tick number, counting from 0: Purr's `Time.tick`.
static var tick: int:
	get:
		var runner := _runner()
		return runner.packet.tick if runner and runner.packet else 0

## The length of a tick in seconds: Purr's `Time.dt`.
static var dt: float:
	get:
		return _tick_dt()

## The seconds since the match started: Purr's `Time.t`.
static var t: float:
	get:
		return float(tick) * _tick_dt()

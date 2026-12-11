## Execution stages for ordering simulated tick functions with `Simulated.on(tick, fn).before(...)` / `.after(...)`.
##   Simulated.on(tick, _prep).before(Stages.TICK)
##   Simulated.on(tick, _after_phys).after(Stages.PHYSICS)
class_name Stages
extends Object

const TICK := &"tick"
const PHYSICS := &"physics"

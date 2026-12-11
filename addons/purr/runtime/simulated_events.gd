## An events autoload: the signals of a script that extends it are events of the whole match, not of a node. Add the
## script as an autoload (Project Settings > Globals), say `Events`, and
##   signal round_over(winner: int)            # in events.gd, `extends SimulatedEvents`
##   Events.round_over.emit(3)                 # simulated code: sent to the whole match
##   func _on_round_over(winner: int) -> void  # a simulated script's handler: runs for each of its nodes
##   Simulated.local(Events.round_over, _banner)       # this machine's code, as the match runs the tick
##   Simulated.verified(Events.round_over, _banner)    # ...once the server confirmed it
## Its signals are all simulated code reaches of it: its fields and functions are this machine's, as any autoload's.
## See addons/purr/docs/getting-started.md for more.
class_name SimulatedEvents
extends Node

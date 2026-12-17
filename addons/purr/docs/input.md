# Input and commands

## Reading input

Make your actions in **Project Settings > Input Map** and read them in a tick, as usual:

```gdscript
func _sim_tick(_delta: float) -> void:
	var move := Input.get_vector("move_left", "move_right", "move_up", "move_down")
	linear_velocity = Vector3(move.x, 0.0, move.y) * 8.0
	if Input.is_action_just_pressed("fire"):
		fire()
```

It is the input of the player who owns the node, on every machine: you never send it yourself. These work in simulated
code: `get_vector`, `get_axis`, `is_action_pressed`, `is_action_just_pressed` and `is_action_just_released`.

## Commands: a menu that changes the match

A button in a HUD can't change the match directly. It sends a command, which the match runs on every machine:

```gdscript
# In a simulated script
func _ready() -> void:
	Simulated.command(rename).with_ownership()         # Only this node's owner may send it
	Simulated.command(toggle_slow_mo).with_sender()    # Anyone may, and the first parameter says who


func rename(new_name: String) -> void:
	display_name = new_name


func toggle_slow_mo(_sender: int) -> void:
	Match.time_scale = 0.5 if Match.time_scale > 0.75 else 1.0
```

```gdscript
# In the HUD, a plain script
Simulated.send_command(player.rename, ["Ace"])
Simulated.send_command(arena.toggle_slow_mo, [])
```

Pick one of the two on every command. `.with_ownership()` is what a player does to their own things. With
`.with_sender()` the sender comes first and you decide what they may do: check it, as a cheater can send anything.

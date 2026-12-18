<!-- Written by the framework's docs tool from its shared page commands.md: edit that page and write it again, not this file. -->

# Commands and ownership

A button, a menu, a chat box or a test is this machine's code: it can't change the match by itself. It sends a
**command**. The command goes to the match, and every machine runs it on the same tick, with the player who sent it.

Every command says who may send it:

- **Only the owner** of the object it is called on (see [owners](spawning.md)). Use this for what a player does to
  their own things.
- **Any player**, with the sender handed to the command. Check the sender yourself before acting: a cheater can send
  any command with any values.

A command with neither is refused.

```gdscript
class_name Racer
extends SimulatedIdentity

var display_name := "Player"
var taken := false
var cheers := 0
var last_cheer := 0


func _ready() -> void:
	Simulated.command(rename).with_ownership()    # Only the player who owns this racer may rename it
	Simulated.command(claim).with_sender()        # Any player, and the first parameter says who
	Simulated.command(cheer).with_sender()


func rename(new_name: String) -> void:
	if new_name.length() == 0 or new_name.length() > 16:
		return
	display_name = new_name


func claim(sender: int) -> void:
	if taken:
		return
	taken = true
	give_ownership(sender)


func cheer(sender: int) -> void:
	cheers += 1
	last_cheer = sender
```

## Sending a command from this machine's code

Call the command from plain code, as a method of the object. The call doesn't run the command's code there and then:
it sends the command, and the match runs it on every machine at a tick. A field the command changes has its new value
from that tick on, not right after the call. The sender isn't passed: the match fills it in.

```gdscript
extends CanvasLayer

@export var racer: Racer


func _on_rename_pressed(text: String) -> void:
	Simulated.send_command(racer.rename, [text])


func _on_claim_pressed() -> void:
	Simulated.send_command(racer.claim, [])


func _on_cheer_pressed() -> void:
	Simulated.send_command(racer.cheer, [])
```

`Simulated.send_command(node.function, [values])` takes the command's values in an array, without the sender. It works
from any plain script and from `_process`. Simulated code doesn't send commands: it calls a function of the match
directly (calling a command there is refused, PGD0072).

## What a command can carry

Numbers, bools, `String`, vectors, a node of a simulated script (its entity), and typed arrays of plain values
(`Array[int]`, `PackedInt32Array`). An `Array[String]`, a `PackedStringArray`, and arrays or dictionaries inside each
other are refused (PGD0055).

Held input (moving, a trigger held down) isn't a command: it is [input](input.md), sent every tick.

A command may also change who sees what: a hand of cards shown to everyone when its player folds, the table's cards
for the players who sat down. [Hiding state from players](visibility.md#audiences-of-several-players) has a
turn-based card table built of commands and audiences.

## Refused

- `Simulated.command(fn)` with neither `.with_sender()` nor `.with_ownership()`, or written anywhere but at the top of
  `_ready()` (PGD0097).
- `@rpc` on a simulated script (PGD0096): register the function with `Simulated.command` instead.

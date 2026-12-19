<!-- Written by the framework's docs tool from its shared page commands.md: edit that page and write it again, not this file. -->

# Commands and ownership

A button, a menu, a chat box or a test is this machine's code: it can't change the match by itself. It sends a
**command**. The server chooses the tick and supplies the player who sent it. In a full-world match the clients
run the same command on that tick. With [visibility](visibility.md), only the server runs it. Each client receives
the results it may see.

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

Call the command from plain code as a method of the object. Leave out the sender. The call queues a request.
Read the result when the match applies it. Even a successful send can reach a handler whose game rules refuse it.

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

## Acting on a predicted turn

A client can show tick 90, when the stone stops, while the server is still on tick 87. A launch sent now can
run on tick 88 and fail the server's “still moving” check. The request carries no instruction to wait for tick 90.
It can also run later if delivery takes time or an earlier ordered command is missing.

For a one-shot action, enable the button on a [verified event](events.md) announcing the turn. Still check the
sender, turn and phase in the handler. Two players can act on the same confirmed state.

For example, give a shared machine each job's round, ticket and step. Send all three with a request. Reject a
stale ticket or step, report a busy arm separately, and advance the step on success. A second request for the
same step then can't operate the arm twice. Retry a busy request only while that same step is current, with a
deadline. A fixed delay alone can't tell you whether the first request succeeded.

To diagnose a refusal, record the requested step and the client's predicted and verified ticks at send time.
Compare them with the server's execution tick, sender, current step and reason for refusal. A rejection count
alone can't distinguish a busy arm from a step another player already took.

A command may also change who sees what: a hand of cards shown to everyone when its player folds, the table's cards
for the players who sat down. [Hiding state from players](visibility.md#audiences-of-several-players) has a
turn-based card table built of commands and audiences.

## Refused

- `Simulated.command(fn)` with neither `.with_sender()` nor `.with_ownership()`, or written anywhere but at the top of
  `_ready()` (PGD0097).
- `@rpc` on a simulated script (PGD0096): register the function with `Simulated.command` instead.

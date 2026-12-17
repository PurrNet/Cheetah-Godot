# Your first game

A cube for each player, moved with the arrow keys, played by two people. It takes two scripts, two scenes and about ten
minutes. You need Godot 4.4 or newer. Every page is listed in [index.md](index.md).

## 1. Install

1. Download [the addon's zip](https://github.com/PurrNet/Cheetah-Godot/archive/refs/heads/main.zip).
2. In Godot, open the **AssetLib** tab at the top, press **Import...**, pick the zip and press **Install**. You now have
   `addons/purr/plugin.cfg`. (Unpacking the zip's `addons` folder into your project does the same.)
3. Open **Project > Project Settings > Plugins** and tick **PurrNet Cheetah**.

The addon builds your game with a program named `purr`. It downloads the right version the first time, about 70 MB, and
the **Cheetah** panel at the bottom of the editor shows how far it is. You can go on meanwhile.

## 2. Write a simulated script

A player who moves with the arrow keys. Save it as `mover.gd`:

```gdscript
class_name Mover
extends SimulatedIdentity

@export var speed := 5.0


func _ready() -> void:
	Simulated.on(tick, _move)


# Once a tick, on every machine, with the input of the player who owns this node
func _move(delta: float) -> void:
	var input := Input.get_vector("ui_left", "ui_right", "ui_up", "ui_down")
	position += Vector3(input.x, 0.0, input.y) * speed * delta
```

Extending `SimulatedIdentity` instead of `Node3D` makes the node part of the match. The server is in charge of it, your
own moves show at once, and every machine ends up with the same result.

Something has to make a cube for each person who joins. Save it as `spawner.gd`:

```gdscript
class_name Spawner
extends SimulatedIdentity

@export var player_scene: PackedScene
var joined := 0


func _ready() -> void:
	Simulated.on(Simulated.player_joined, _join)


func _join(player: int) -> void:
	var body := player_scene.instantiate() as Mover
	body.position = Vector3(joined * 2.0, 0.0, 0.0)
	body.give_ownership(player)   # Their input moves it
	add_sibling(body)
	joined += 1
```

`speed` and `joined` are the match's state: the same on every machine, sent and corrected for you.

## 3. Make the scenes

1. **The player**: a new scene with a `Node3D` root named `Player`. Add a `MeshInstance3D` child and give it a
   **New BoxMesh**. Attach `mover.gd` to the root. Save it as `player.tscn`.
2. **The level**: a new scene with a `Node3D` root named `Main`. Add a `Camera3D` at (0, 8, 8), turned -45 degrees
   around X, and a `DirectionalLight3D`.
3. Add a `Node3D` child named `Spawner` and attach `spawner.gd`. Drag `player.tscn` onto its **Player Scene**.
4. Save it as `main.tscn` and make it the main scene: right-click it in the FileSystem dock > **Set as Main Scene**.

## 4. Press Play

Press **F5**. Your cube is in the middle and the arrow keys move it. You are playing a match alone, as its host.

If `purr` is still downloading, Play waits and starts by itself. If a script has a mistake, the game doesn't start: the
Cheetah panel lists it, and a double-click opens the line.

## 5. Play with someone

Add a `CanvasLayer` named `Menu` to `main.tscn`, with this script. Save it as `menu.gd`:

```gdscript
extends CanvasLayer

var _line := Label.new()
var _code := LineEdit.new()


func _ready() -> void:
	var box := VBoxContainer.new()
	add_child(box)
	box.add_child(_line)
	_code.placeholder_text = "Room code"
	box.add_child(_code)
	_button(box, "Host", func() -> void: Session.open())
	_button(box, "Join", func() -> void: Session.join(_code.text.strip_edges()))
	Session.disconnected.connect(func(_reason: Session.Reason, message: String) -> void: _line.text = message)


func _button(box: Control, text: String, pressed: Callable) -> void:
	var button := Button.new()
	button.text = text
	button.focus_mode = Control.FOCUS_NONE   # The arrow keys stay the cube's
	button.pressed.connect(pressed)
	box.add_child(button)


func _process(_delta: float) -> void:
	if Session.room != "":
		_line.text = "Room: " + Session.room
```

It extends a plain Godot class, so it isn't part of the match: it runs on this machine alone.

1. Open **Debug > Customize Run Instances...**, tick **Enable Multiple Instances** and set it to 2.
2. Press Play. Two windows open, each playing its own match.
3. In one, press **Host**. After a moment it shows a room code.
4. In the other, type the code and press **Join**. Both windows now show two cubes.

The same works between two computers anywhere: the room is on PurrNet's relay, so nobody opens a port. Until you link a
PurrNet project (at the top of the Cheetah panel), rooms are on a shared test relay, which isn't for a released game.
[Networking](networking.md) has the local network, dedicated servers and what happens when the host leaves.

Both machines need the same scripts and scenes. A Join from another version is refused with a sentence that says so.

## Before you write more

- **Simulated code only changes the match.** Sounds, particles, animations and UI belong to one machine. Put them in
  `_process`, or in `Simulated.view(func(): ...)` inside a simulated function ([Views and local code](views.md)).
- **A field whose name starts with `_` is this machine's own.** Every other typed field is the match's
  ([Simulated scripts](scripts.md)).
- **Plain scripts may read the match, not change it.** A HUD reads `player.score`; to change something it sends a
  command ([Input and commands](input.md)).
- **Set everything on a new node before `add_child`.** Its position, its fields and its owner
  ([Spawning](spawning.md)).

Next: [Simulated scripts](scripts.md), or [Physics](physics.md) for bodies that fall and collide.

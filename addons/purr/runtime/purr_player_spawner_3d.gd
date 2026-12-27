@tool
@icon("res://addons/purr/icons/PurrPlayerSpawner3D.svg")
## Spawns a scene for each player who joins the match, and gives it to them. Works with GDScript and C# players, with no
## code. A player who comes back while their node is still there goes on with it.
class_name PurrPlayerSpawner3D
extends Node3D

## Spawned for each player who joins, who then owns it. Its root needs a simulated script.
@export var player_scene: PackedScene:
	set(value):
		player_scene = value
		update_configuration_warnings()
## Where players appear, in turn, like Marker3D nodes. They go with the spawner. With none, players appear at the spawner.
@export var spawn_points: Array[Node3D] = []
## Remove a player's node when they leave the match.
@export var despawn_on_leave := true


func _get_configuration_warnings() -> PackedStringArray:
	return [] if player_scene != null else ["Set Player Scene, or no player gets a node."]

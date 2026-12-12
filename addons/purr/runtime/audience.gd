## A set of players permitted to receive simulated state.
## Used with [Visibility] to hide entities or components from players outside the audience.
class_name Audience
extends RefCounted

## Every player in the match.
static var all: Audience:
	get:
		return Audience.new()

## No players.
static var none: Audience:
	get:
		return Audience.new()

## An audience containing only this player.
static func only(_player: int) -> Audience:
	return Audience.new()

## An audience containing every player in the list.
static func from(_players: Array[int]) -> Audience:
	return Audience.new()

## Adds a player to this writable audience.
func add(_player: int) -> void:
	pass

## Removes a player from this writable audience.
func remove(_player: int) -> void:
	pass

## Whether this audience includes the given player.
func contains(_player: int) -> bool:
	return false

## The match's network on a MultiplayerPeer the game made (ENet, WebRTC, Steam's), supplied to the embed as
## PurrUdpNetwork's UDP is (purr/embed.h, "The match's network from the other program"). The game makes the peer a
## server or a client, as Godot's own multiplayer has it, and hands it to the runner (`Purr.multiplayer_peer`); Open
## then hosts on it and Join joins through it. Each datagram goes unreliable on channel 0: the match resends what it
## must. PurrRunner drives it: before_frame, the embed's frame, after_frame.
class_name PurrPeerNetwork
extends RefCounted

const IDLE := 0
const HOST := 1
const JOIN := 2
const FAILED := 4               # purr_disconnect_reason's PURR_DISCONNECT_FAILED
const SERVER := 1               # Godot's peer id of a server

var peer: MultiplayerPeer

var _serial := -1
var _ask := IDLE
var _numbers := {}      # hosting: Godot's peer id -> the match's peer number
var _ids := {}          # hosting: the match's peer number -> Godot's peer id
var _next_peer := 1
var _connected := false # joining: the host was reached


func _init(p: MultiplayerPeer) -> void:
	peer = p
	peer.peer_connected.connect(_arrived)
	peer.peer_disconnected.connect(_gone)


var _sim: Object


## What arrived since the last frame, handed to the match before it runs
func before_frame(sim: Object) -> void:
	_sim = sim
	if _ask == IDLE:
		return
	peer.poll()
	if _ask == JOIN and not _connected:
		match peer.get_connection_status():
			MultiplayerPeer.CONNECTION_CONNECTED:
				_connected = true
				sim.network_peer(_serial, 0, true)
			MultiplayerPeer.CONNECTION_DISCONNECTED:
				_ask = IDLE
				sim.network_failed(_serial, FAILED, "the game's MultiplayerPeer didn't reach the host: it was made a client of an address and port no host answers on, or it was closed.")
				return
	var batch := PackedByteArray()
	while peer.get_available_packet_count() > 0:
		var from := peer.get_packet_peer()
		var data := peer.get_packet()
		var number := 0
		if _ask == HOST:
			if not _numbers.has(from):
				_arrived(from)
			number = _numbers[from]
		PurrUdpNetwork._append(batch, number, data)
	if not batch.is_empty():
		sim.network_in(_serial, batch)


## What the frame wrote, sent; then what the match asks of the network now
func after_frame(sim: Object) -> void:
	_sim = sim
	var out: PackedByteArray = sim.network_out()
	var i := 0
	while i + 8 <= out.size():
		var number := out.decode_u32(i)
		var size := out.decode_u32(i + 4)
		var to := -1
		if _ask == HOST:
			to = _ids.get(number, -1)
		elif _ask == JOIN and _connected:
			to = SERVER
		if to > 0:
			peer.transfer_mode = MultiplayerPeer.TRANSFER_MODE_UNRELIABLE
			peer.transfer_channel = 0
			peer.set_target_peer(to)
			peer.put_packet(out.slice(i + 8, i + 8 + size))
		i += 8 + ((size + 3) & ~3)
	var n: Dictionary = sim.network_of()
	if n.get("serial", -1) != _serial:
		_start(sim, n)


## Forgets the match's peers; the peer itself is the game's, and stays as it is
func close() -> void:
	_numbers.clear()
	_ids.clear()
	_next_peer = 1
	_connected = false
	_ask = IDLE


func _start(sim: Object, n: Dictionary) -> void:
	close()
	_serial = n.serial
	_ask = n.ask
	if _ask == IDLE:
		return
	if _ask == HOST and peer.get_unique_id() != SERVER:
		_ask = IDLE
		sim.network_failed(_serial, FAILED, "Open hosts on the game's MultiplayerPeer, and it isn't a server: make it one first (ENetMultiplayerPeer's create_server(port)), then set Purr.multiplayer_peer.")
		return
	if _ask == JOIN and peer.get_unique_id() == SERVER:
		_ask = IDLE
		sim.network_failed(_serial, FAILED, "Join goes through the game's MultiplayerPeer, and it's a server: make it a client of the host (ENetMultiplayerPeer's create_client(address, port)), then set Purr.multiplayer_peer.")
		return
	if _ask == HOST:
		# What a player joins by is the game's to say: the peer has no address of its own to give
		sim.network_address(_serial, "multiplayer_peer")


func _arrived(id: int) -> void:
	if _ask != HOST or _numbers.has(id) or _sim == null:
		return
	_numbers[id] = _next_peer
	_ids[_next_peer] = id
	_next_peer += 1
	_sim.network_peer(_serial, _numbers[id], true)


func _gone(id: int) -> void:
	if _sim == null:
		return
	if _ask == HOST and _numbers.has(id):
		_sim.network_peer(_serial, _numbers[id], false)
		_ids.erase(_numbers[id])
		_numbers.erase(id)
	elif _ask == JOIN and id == SERVER and _connected:
		_connected = false
		_sim.network_peer(_serial, 0, false)

# Networking

Play starts a match on this machine, with you as its host. `Session` opens it to others, joins theirs and leaves.

## Rooms

```gdscript
Session.open()          # Others can join. Session.room has the code a moment later
Session.join(code)      # Join theirs
Session.leave()
```

Rooms go through PurrNet's relay, so players anywhere can join and nobody opens a port. `Session.room` is `""` until the
room is ready: read it in `_process`, not on the next line.

Until you link a PurrNet project, rooms are on a shared test relay, which isn't for a released game. **Sign In & Link
Free Project**, at the top of the Cheetah panel, makes one and links it.

The host can also call `Session.kick(player)`, `ban(player)`, `close()` (nobody new joins) and `end()` (it ends for
everyone). `Session.disconnected` says why a match ended ([Who may join a match](who-joins.md)).

**Project Settings > Cheetah > Max Players** is how many can play, 4 unless you change it.

## The local network

Without the relay, on Godot's own UDP:

```gdscript
Purr.godot_network = true
Session.open(7777)                       # The host
Session.join("192.168.1.20:7777")        # The others
```

Or let players find a host without typing: `Purr.host_found.connect(func(room): Session.join(room))`, then
`Purr.find_hosts()`.

## When the host leaves

The match ends for everyone, unless **Project Settings > Cheetah > Host Migration** is on. Then another player becomes
the host and the match goes on. It works in relay rooms, not with `Purr.godot_network`, and not in a game that hides
information from players ([Hidden information](hidden.md), [chunks](worlds.md#endless-worlds)).

## Dedicated servers

A server runs the match without Godot and without a player.

1. **Project > Tools > Cheetah: Build Dedicated Server...** builds it. Choose whether exported games or the editor's
   Play will join it, and Windows or Linux.
2. Start it: `my-game-server --port 7777 --udp-only --anonymous`. `--anonymous` lets anyone in. Leave it out when your
   game [checks who joins](who-joins.md). `--help` lists the rest.
3. In the game, leave `Purr.godot_network` off and connect:

```gdscript
Session.connect_to("203.0.113.5/0", 7777)      # The first player: /0 starts a match. Session.room then names it
Session.connect_to(room, 7777)                 # The others, with that name
```

## How the connection is doing

`Purr.status` is a dictionary for a HUD: `ping_ms`, `player`, `server`, `room`, `sent_bytes`, `received_bytes`,
`verified_tick`, `predicted_tick` and `resyncs`.

## Joining late

Someone who joins in the middle has the match as it is at once. `Simulated.local` and `Simulated.verified` don't run
again for what happened before they came, so draw what lasts (an open door) from a field, not from an event.

## Two builds that differ

Every machine needs the same scripts and scenes. A join from another build is refused, and the message says so.

## Returning players and level changes

Keep inventory and the current level in simulated state. To change level within a match, advance the level there and let
each view rebuild its scenery from that value: changing a scene on one machine doesn't change it on the others.

A player who comes back is a new claim on what they had. Have the host check who they are before it gives it back: a
name or a seat number the client sends could be anyone's. An authenticator does that, and makes one account one player
of the match ([who may join](who-joins.md)).

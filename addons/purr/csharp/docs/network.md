<!-- Written by the framework's docs tool from its shared page network.md: edit that page and write it again, not this file. -->

# Where a match is played

Pressing Play starts a match on this machine, with this machine as its host. `Session` opens that match to others,
joins theirs and leaves. These are plain calls, made from a menu's buttons:

```csharp
using Godot;
using PurrNet.Cheetah;

public partial class Lobby : Control
{
    LineEdit Code => GetNode<LineEdit>("Code");

    public void Host() => Session.Open(7777);                   // others can join, by its code or on UDP port 7777
    public void JoinRoom() => Session.Join(Code.Text);          // join the match with that code
    public void Direct() => Session.ConnectTo(Code.Text, 7777); // join a machine at that address, like "192.168.1.20"
    public void Leave() => Session.Leave();                     // leave it
    public void Alone() => Session.Start();                     // a match of this machine's own again, as Play starts one

    public override void _Process(double delta) => GetNode<Label>("Room").Text = Session.Room;   // what others join with
}
```

The room is empty until the match is open: show it every frame, not on the line after the call.

A guest can read the joined code in `Session.room` (C# `Session.Room`) once connected. Use it for the room label.
A solo match can have an empty code, and a successful join request can still be waiting for the host.

To hide the menu when a guest is playing, read `Purr.status` each frame. In C# use
`GetNode<Node>("/root/Purr").Get("status").AsGodotDictionary()`. The `state` entry is 0 for offline, 1 while
connecting and 2 while playing. A guest has `state` equal to 2 and `server` false. A solo player also has
`state` equal to 2, with `server` true. On a host, `open` tells you whether it accepts new players.

`Session.leave()` (C# `Session.Leave()`) starts a fresh solo match with you as host and the tick back at 0.
You can omit the extra start call. Handle `Session.disconnected` (C# `Session.Disconnected`) to capture the
reason and message when you leave or a join fails. A later frame may already describe another match.

**A refused join leaves you offline** (`state` 0). The previous solo match is gone. Keep the menu outside the
match so it can show the message and let the player retry. To resume solo, call `Session.start()` (C# `Session.Start()`)
from the disconnect handler after a refusal such as Full or Closed. Skip that call on Left because leave already
starts a match. Wait for state 2 before looking for the new match's objects.

The host also decides who stays:

| C# | GDScript | TypeScript | What it does |
|---|---|---|---|
| `Session.Kick(player, message)` | `Session.kick(player, message)` | `Session.kick(player, message)` | Removes a player. They hear `Kicked` and your message |
| `Session.KickAll(message)` | `Session.kick_all(message)` | `Session.kickAll(message)` | Removes every player on another machine |
| `Session.Ban(player, message)` | `Session.ban(player, message)` | `Session.ban(player, message)` | Removes a player and keeps them out for the rest of the match |
| `Session.Unban(player)` | `Session.unban(player)` | `Session.unban(player)` | Lets a banned player join again |
| `Session.Close()` | `Session.close()` | `Session.close()` | Nobody new joins. Players already in it stay |
| `Session.End()` | `Session.end()` | `Session.end()` | Ends the match for everyone |

A machine that leaves a match, is removed from one or can't join one hears why: see
[Show why a join failed](who-joins.md#show-why-a-join-failed).

## How many can play

**Project Settings > Cheetah > Max Players**, 4 unless you change it, or `maxPlayers` in your
`[assembly: Settings(...)]` where the game has one.

Every machine in a match needs a build with the same number. The game's other settings are in
[A game's settings](settings.md).

## Rooms on PurrNet's relay

Call `Session.Open()` with the default transport to open a room on PurrNet's relay.

A player anywhere can join with the room code. Nobody needs to forward a port.

Until you link your PurrNet project, rooms are on PurrNet's shared test relay, which is not for a released game.

**Sign In & Link Free Project**, at the top of the Cheetah panel, makes a project and links it.

With a port, the room also listens on that UDP port: a machine on the same network, or a player on this one, joins it
directly at the host's address (`"127.0.0.1"` on this one), with no relay between them.

## Your own network, no relay

Godot's own UDP carries the match instead of the relay. Set it on the `Purr` autoload before the match opens:

```csharp
using Godot;
using PurrNet.Cheetah;

public partial class LocalLobby : Control
{
    Node Purr => GetNode("/root/Purr");

    public override void _Ready()
    {
        Purr.Set("godot_network", true);                        // the next match opened or joined goes on Godot's UDP
        Purr.Connect("host_found", Callable.From<string>(room => Session.Join(room)));
    }

    public void Host() => Session.Open(7777);                   // Session.Room becomes "<this machine's address>:7777"
    public void Find() => Purr.Call("find_hosts");              // hosts on this network, found without typing
}
```

A machine that knows the address joins with `Session.Join("192.168.1.20:7777")`. `Purr.Call("find_hosts", false)` stops
looking.

`Purr.Set("bind_address", "127.0.0.1")` makes Godot's network listen on this machine alone (`"*"`, every address of
the machine, is the default): two Godots on one machine set it on both, before they open and join.

On the internet, a host behind a router forwards the port (UDP) and gives its public address out by hand: a machine
doesn't know its own.

## The same build on both sides

A match is joined only by a build of the same scripts and scenes: after a change, build the game again. A join that is
refused says why ([When a join is refused](refused-join.md)).

## Joining late

Someone who joins in the middle gets the match as it is at once. Events that happened before they came don't run again
on their machine, so draw what lasts (an open door) from a field, not from an event.

## Returning players and level changes

Keep inventory and the current level in simulated state. A local scene change affects only that machine.

A player who comes back is a new claim on what they had. Have the host check who they are before it gives it back: a
name or a seat number the client sends could be anyone's. An authenticator does that, and makes one account one player
of the match ([Who may join a match](who-joins.md)).

## When the host leaves

The match ends for everyone, and each player hears `ServerLeft`, unless host migration is on. Then another player's
machine becomes the host and the match goes on, with everyone's state and player number kept.

**Project Settings > Cheetah > Host Migration**, or `hostMigration = true` in your `[assembly: Settings(...)]` where
the game has one. It works in relay rooms, not on Godot's UDP and not for a machine joined with `Session.ConnectTo`.

No player holds the whole world in a game that hides state from players, so host migration doesn't go with
[Visibility](visibility.md) or [chunks](chunks.md).

## Dedicated servers

A dedicated server runs the match with no engine and no player in it, where players reach it.

Build it with **Project > Tools > Cheetah: Build Dedicated Server...**. Choose whether exported games or the editor's
Play join it (the other is refused), and Windows or Linux.

A Linux server can be built on any system. It runs on Ubuntu 20.04, Debian 11 and newer with nothing to install.
After copying it there from Windows, run `chmod +x` on it once.

Start it with `--port <n>`, `--anonymous` (anyone may make and join matches; a game with an
[authenticator](who-joins.md) asks that instead, and needs no `--anonymous`) and `--udp-only` (direct UDP, without a
room on the relay). `--help` lists the rest.

The first player asks the server for a match with `/0`, and the others join that match by the room it names:

```csharp
using Godot;
using PurrNet.Cheetah;

public partial class ServerLobby : Node
{
    public void First() => Session.ConnectTo("203.0.113.5/0", 7777);   // /0 makes a match. Session.Room then names it
    public void Others(string room) => Session.ConnectTo(room, 7777);  // the others, with that name
}
```

A join without `/<match>` gets no match.

Leave Godot's UDP off to join a server: it's for matches between players.

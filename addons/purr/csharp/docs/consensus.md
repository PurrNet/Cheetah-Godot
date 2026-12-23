<!-- Written by the framework's docs tool from its shared page consensus.md: edit that page and write it again, not this file. -->

# Playing together with Consensus

In a Consensus room, **every player is a client**. The relay runs the clock and closes each tick with the
same set of inputs for everyone. Each machine predicts its own actions, then corrects its simulation if
the agreed inputs differ. The person who created the room can leave and everyone else can keep playing.

## Turn it on

It's on already: Consensus is the default. While you play from the editor, rooms work with nothing set up.

**Before you export**, link a PurrNet project at the top of the **Cheetah** panel: a new free one, or one you already
have. Without one, an exported game can't open or join rooms.

If your project was set to **Player Hosted**, change **Project Settings > Cheetah > Hosting Mode** to **Consensus**. A
`PurrRunner` node can have its own choice in the Inspector.

## Open a room and join it

```csharp
Session.Open();        // Create a room. Session.Room has its code.
Session.Join(code);    // Join it, or return to the seat you left.
Session.Leave();
```

- Opening a room starts a **new match** in it. What you played alone before isn't kept.
- Your current match keeps running until the room lets you in. If the room can't open, you stay in it and hear why.
- After a lost connection, join with the same code to get your seat back. A restarted game is a new player.
- When the last player leaves on purpose, the room closes at once. After a lost connection it stays for two minutes.
- To end the match for everyone, finish it in simulated code. No player's machine can end it alone, so ending the
  session does nothing here.

- **Region** is beside Hosting Mode. Leave it empty for the region that answers first.
- Opening with a port, such as 7777, is always Player Hosted.

## When a room won't open

- **No project**: rooms without one work only while you play from the editor. Link one at the top of the Cheetah panel
  and export again. Rooms made with a project and rooms made without one are apart.
- **Unregistered build**: a room takes only builds its project knows. Sign in there as a member of the project. Then
  opening a room in Play registers what you play, and an export registers what it carries.
- **Exporting on a build machine**: set `PURR_CONSENSUS_PUBLISHER_TOKEN` to the token on your project's Relay page.
- **Another build**: everyone in a room runs the same one. Export again after you change the simulation.

## What a room takes

- 2 to 64 players, at 1 to 120 ticks a second.
- Up to 254 bytes of input from each player every tick.
- Players up to about 400 ms from the room's region. Farther away, their inputs come too late to count: they move on
  their own screen and are put back. The machine it happens on warns about it. Pick a region near all the players.
- Nothing that needs a host: [hiding state](visibility.md), [endless worlds](chunks.md),
  [hitting what a player saw](physics.md#hitting-what-a-player-saw) and
  [your own check of who joins](who-joins.md) need a Player Hosted game or a dedicated server.
- No [native functions](native-functions.md) while the match starts.
- Every player's machine has the whole match, so a changed game could read what another player should not see.

A game that asks for more hears which limit it met when it opens a room.

While you're in a room, a change you save waits until you leave it. The match you're in plays on.

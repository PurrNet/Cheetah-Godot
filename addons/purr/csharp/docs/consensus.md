<!-- Written by the framework's docs tool from its shared page consensus.md: edit that page and write it again, not this file. -->

# Playing together with Consensus

In a Consensus room, **every player is a client**. The relay runs the clock and closes each tick with the
same set of inputs for everyone. Each machine predicts its own actions, then corrects its simulation if
the agreed inputs differ. The person who created the room can leave and everyone else can keep playing.

## Turn it on

1. Set **Project Settings > Cheetah > Hosting Mode** to **Consensus**. New projects start with it. An older one stays
   **Player Hosted** until you change it. A `PurrRunner` node can have its own choice in the Inspector.
2. At the top of the **Cheetah** panel, sign in and link a PurrNet project: a new free one, or one you already have.
   Consensus always needs it. To test without one, on [the shared test relay](network.md#rooms-on-purrnets-relay), set
   Hosting Mode to **Player Hosted**.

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

- **No project**: link one at the top of the Cheetah panel, or set Hosting Mode to **Player Hosted** to test on the
  shared test relay without one.
- **Unregistered build**: a room takes only builds its project knows. Sign in there as a member of the project. Then
  opening a room in Play registers what you play, and an export registers what it carries.
- **Exporting on a build machine**: set `PURR_CONSENSUS_PUBLISHER_TOKEN` to the token on your project's Relay page.
- **Another build**: everyone in a room runs the same one. Export again after you change the simulation.

## What a room takes

- 2 to 32 players, at 1 to 120 ticks a second.
- Up to 254 bytes of input from each player every tick.
- Nothing that needs a host: [hiding state](visibility.md), [endless worlds](chunks.md),
  [hitting what a player saw](physics.md#hitting-what-a-player-saw) and
  [your own check of who joins](who-joins.md) need a Player Hosted game or a dedicated server.
- No [native functions](native-functions.md) while the match starts.
- Every player's machine has the whole match, so a changed game could read what another player should not see.

A game that asks for more hears which limit it met when it opens a room.

While you're in a room, a change you save waits until you leave it. The match you're in plays on.

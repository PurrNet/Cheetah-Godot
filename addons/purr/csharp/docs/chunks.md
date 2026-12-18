<!-- Written by the framework's docs tool from its shared page chunks.md: edit that page and write it again, not this file. -->

# Endless worlds

`Chunks` cuts an endless world into cubes of one size, and keeps only the ones near a player. A **viewer**, on a
player's entity, keeps the chunks around it loaded for that player. A chunk is made when a viewer comes near, and you
fill it. Once nobody has been near it for a while, it goes, and you empty it. Each player is sent only the chunks near
their viewers, with what you put in them.

```csharp
public partial class WorldStreamer : SimulatedIdentity
{
    [On<Events.EarlySpawned>]
    void Configure()
    {
        Chunks.Size = 16f;     // a chunk's side, in metres
        Chunks.Linger = 60;    // ticks a chunk stays after everybody has left it
    }

    [On<Events.PlayerJoined>]
    static void Join(Events.PlayerJoined e)
    {
        // The player's entity: two chunks to each side, one up and down, kept loaded around it
        Spawn(new Explorer(), new PurrChunkViewer { Player = e.Player, Radius = new Vector3I(2, 1, 2) });
    }

    [On<Chunks.Loading>]
    void Fill(Chunk chunk)
    {
        if (chunk.At.Y != 0) return;
        Spawn(new Island { ChunkKey = chunk.Key }, inChunk: chunk);   // sent only to players near the chunk
    }

    [On<Chunks.Unloading>]
    void Empty(Chunk chunk)
    {
        foreach (var island in FindAll<Island>())
            if (island.ChunkKey == chunk.Key)
                Destroy(island.Entity);
    }
}
```

## What a chunk has

| Member | What it is |
|---|---|
| `chunk.At` | Its place on the grid of chunks (`Vector3I`) |
| `chunk.Center` | Its middle, in the world |
| `chunk.Dimension` | Its dimension |
| `chunk.Key` | Text that names it, to save and load it by |
| `chunk.Group`, `chunk.Audience` | Its visibility group, and the players near it this tick (see [Hiding state from players](visibility.md)) |
| `chunk.Unloading` | Whether it is going |
| `Chunks.ChunkAt(position, Chunks.Size)` | The place on the grid of the chunk a point is in |

## Rules

- **A viewer needs its player.** A viewer whose player isn't set keeps nothing loaded.
- **What you put in a chunk is yours to remove.** Putting something in a chunk decides who is sent it; it doesn't
  destroy it when the chunk goes. Destroy it when the chunk is unloading, if it should leave the match too.
- **Dimensions are worlds apart.** A viewer sees only its own dimension's chunks. Change a viewer's dimension to move
  its player to another: the old chunks go after the linger, and the new ones are made and filled.
- **The server holds every loaded chunk**, and each player only those near them. So chunks don't go together with
  host migration (see [When the host leaves](network.md#when-the-host-leaves)).

- `PurrChunkViewer` works on any entity with a place: a plain object, a body or a character controller. Its
  `dimension` moves it between dimensions.
- `Spawn(..., inChunk: chunk)` puts a new entity in a chunk; `Chunks.Attach(entity, chunk)` puts one that already
  exists there.
- Commands run on the server alone in a match that hides the world from players, and the local and verified events
  and `View(...)` lambdas they cause reach each player who may see them.

## Rooms, areas and levels

A match is one world: its scene, and what code spawns into it. What a game calls its rooms or areas are parts of that
world, and an endless world of chunks is only one of them:

| You want | In the match |
|---|---|
| Rooms of a level, a house, an arena split in parts | Parts of the scene. Walls keep bodies apart; collision layers keep one part's bodies from touching another's ([Layers](physics.md#layers)) |
| To know who is in which room | A trigger for each room, and its touches ([Touches](physics.md#touches)) |
| A room players outside it can't see into | A visibility group for what's in it ([Hiding state from players](visibility.md)) |
| A big world, only the parts near players | Chunks, above |
| Worlds apart in one match (an instance per team) | Chunk dimensions: each team's viewers in a dimension of its own |
| Another level | A scene loaded by simulated code ([Restarting, the next level, and scenes beside each other](scene-loads.md)) |

Dimensions decide who is sent what, not what collides: put them apart in space too, or on other collision layers. A
room of [Networking](network.md#rooms-on-purrnets-relay) is a whole match: one room is one match.

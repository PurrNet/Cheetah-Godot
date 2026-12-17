# Hidden information

What a player's machine receives, a cheater can read. `Visibility` keeps a node, or one script's data, from being sent
to the players who shouldn't have it: cards in a hand, an enemy behind a wall.

First say who may see, with an `Audience`:

```gdscript
var mine := Audience.only(owner_id)         # also Audience.all, Audience.none, Audience.from(players)
mine.add(teammate)
```

Then hide with it:

| Call | Hides |
|---|---|
| `Visibility.set_component(self, SecretVault, mine)` | One script's data. The node itself is still seen |
| `Visibility.set_group(self, group)` | The whole node, for everyone outside the group |

`Visibility.create_group(audience)` makes a group several nodes can share, `update_group` changes who is in it, and
`destroy_group` ends it. `reset_component` shows a script's data again. A node that is being spawned can be given its
group before `add_child`.

`Simulated.local(shown, ...)` and `Simulated.local(hidden, ...)` run on a machine as a node appears or disappears there.

**The host sees everything**, because the host's machine runs the match. Where that matters, use a
[dedicated server](networking.md#dedicated-servers). Hiding doesn't go together with
[host migration](networking.md#when-the-host-leaves).

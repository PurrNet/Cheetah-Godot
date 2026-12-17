# PurrNet Cheetah for Godot: the guides

New here? Make [your first game](getting-started.md), then read [Simulated scripts](scripts.md).

## The basics

| Page | What it answers |
|---|---|
| [Your first game](getting-started.md) | Install, two scripts, press Play, play with someone |
| [Simulated scripts](scripts.md) | Which class to extend, what is the match's and what is this machine's, `_ready()` |
| [Spawning](spawning.md) | A node for each player, bullets, owners, parents, teleporting |
| [Input and commands](input.md) | Reading input, buttons in a menu that change the match |
| [Events](events.md) | Signals between simulated nodes, players leaving, a field that changed |
| [Views and local code](views.md) | Sounds, particles, animation and UI beside the match |

## The world

| Page | What it answers |
|---|---|
| [Physics](physics.md) | Bodies, areas, characters, joints, rays, shape queries, hitting what a player saw |
| [Animation](animation.md) | Animations every machine agrees on, with their events and bones |
| [Time scale and clock](time-scale.md) | `Match.delta_time`, slow motion, pausing |
| [AI and navigation](ai.md) | Behavior trees, paths over walkable ground |
| [Generated worlds](worlds.md) | Meshes made by code, endless worlds in chunks |
| [Random numbers](scripts.md#random-numbers) | `randf()` that agrees on every machine |

## Playing together

| Page | What it answers |
|---|---|
| [Networking](networking.md) | Rooms, the local network, dedicated servers, the host leaving |
| [Who may join a match](who-joins.md) | Your own check of an account, and why a match ended |
| [Hidden information](hidden.md) | Keeping something from a player so it can't be cheated out |
| [Shared play](shared-play.md) | Editing one running match together |

## Making it

| Page | What it answers |
|---|---|
| [Testing and debugging](testing.md) | Tests without a window, checkpoints, the desync check, time travel, replays |
| [Shared libraries](shared-libraries.md) | One piece of simulation used by several games |

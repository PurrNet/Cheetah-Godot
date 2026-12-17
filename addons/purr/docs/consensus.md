<!-- Written by the framework's docs tool from its shared page consensus.md: edit that page and write it again, not this file. -->

# Playing together with Consensus

In a Consensus room, **every player is a client**. The relay runs the clock and closes each tick with the
same set of inputs for everyone. Each machine predicts its own actions, then corrects its simulation if
the agreed inputs differ. The person who created the room can leave and everyone else can keep playing.

The [Unity quickstart](https://github.com/PurrNet/Cheetah-Unity/blob/main/Documentation~/consensus.md)
uses PurrTransport. Other engine bindings need their own Consensus integration.

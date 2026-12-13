<!-- Written by the framework's docs tool from its shared page who-joins.md: edit that page and write it again, not this file. -->

# Who may join a match

Out of the box anyone who has your game can join a match. To let in only people you know (a Steam account, a login, a
password), write one class with two halves. The **joining machine** makes a proof, and the **machine that hosts** checks
it and returns the player's account, or why they can't join.

```csharp
using System;
using System.Net.Http;
using System.Text.RegularExpressions;
using System.Threading.Tasks;
using PurrNet.Simulation;

[assembly: Settings(authenticator = typeof(SteamAuth))]          // once, in any script

public class SteamAuth : MatchAuthenticator<string>
{
    static readonly HttpClient http = new HttpClient();

    // On the machine that joins
    protected override Task<string> GetClientPayload() => SteamTickets.ForWebApi("mygame");

    // On the machine that hosts
    protected override async Task<AuthenticationResult> ValidateClientPayload(string ticket)
    {
        var key = System.Environment.GetEnvironmentVariable("STEAM_KEY");
        var answer = await http.GetStringAsync("https://api.steampowered.com/ISteamUserAuth/AuthenticateUserTicket/v1/" +
            $"?key={key}&appid=480&identity=mygame&ticket={Uri.EscapeDataString(ticket)}");
        var player = Regex.Match(answer, "\"steamid\":\\s*\"(\\d+)\"");
        return player.Success ? AuthenticationResult.Accept(player.Groups[1].Value) : AuthenticationResult.Deny("Steam didn't recognise you.");
    }
}
```

`SteamTickets.ForWebApi` is yours: with Facepunch.Steamworks it's `SteamUser.GetAuthTicketForWebApiAsync(identity)`, and
its bytes as hexadecimal text. A thrown exception ends the join, and its message is what the player reads.

You join matches the same way as before. The proof is sent for you, and a player is in the match only once the check
accepts them.

- **The account is who the player is.** It must be unique to the player and never change, like a Steam ID. Someone who
  leaves and joins again with the same account gets their place back.
- **Don't trust the proof** until you've checked it. Anyone can send anything.
- **Each half may take its time**, up to 30 seconds. The proof is up to 4,096 bytes, and travels encrypted.
- If the check throws, the player is refused and the error is in the host's log.
- The player who hosts isn't asked, as it's their own match.

## What the host can see

The check runs on the machine that hosts. **When a player hosts, they have your check's code and everything in it**, so a
key that must stay secret (Steam's publisher key above) belongs on a server you run. Set it in the server's environment,
and never write it in the script. For matches that players host, use a check that needs no key.

## On a dedicated server

A dedicated server runs the same class. It has no engine in it, so the build puts a small program beside it that does, and
the server starts that program by itself:

```
my-server(.exe)
my-server.auth/            the program: ship it with the server
my-server.authenticator    names it
```

A server built for Linux has Linux' own program beside it, whatever system you build on: the first build downloads it
once. On the Linux machine, `chmod +x my-server` is still all you do.

Environment variables you give the server reach your check. A server built without an authenticator says so and stops,
unless you start it with `--anonymous` to let anyone in.

The program is .NET (about 72 MB), with no Godot in it. The build refuses a check that calls `Godot` and names the line
(`PCS1100`). `GetClientPayload` may call anything, as it only runs in the game.
On Linux, a check that asks a web service needs the machine's OpenSSL and certificates. Ubuntu and Debian servers have them;
in a bare container, `apt-get install openssl ca-certificates`.

## Show why a join failed

When a machine leaves a match, is removed from one or can't join one, you can show why:

```csharp
using Godot;
using PurrNet.Simulation;

public partial class Menu : Control
{
    public override void _Ready() => Session.Disconnected += Gone;
    public override void _ExitTree() => Session.Disconnected -= Gone;

    void Gone(DisconnectReason reason, string message)
    {
        if (reason == DisconnectReason.Denied) GetNode<Label>("Why").Text = message;    // "Steam didn't recognise you."
    }
}
```

A simulated class may hear it as an event of the match's kind too, in a static method:
`[On<Events.Disconnected>, Local] static void Gone(Events.Disconnected gone)`, with `gone.Reason` and `gone.Message`.

| C# | GDScript | TypeScript | What happened |
|---|---|---|---|
| `Left` | `LEFT` | `"left"` | This machine left |
| `TimedOut` | `TIMED_OUT` | `"timed-out"` | The host stopped answering |
| `WrongBuild` | `WRONG_BUILD` | `"wrong-build"` | The host runs another build of the game. `message` says what differs |
| `ServerLeft` | `SERVER_LEFT` | `"server-left"` | The host left |
| `Failed` | `FAILED` | `"failed"` | The match couldn't start or be found |
| `Ended` | `ENDED` | `"ended"` | The match ended for everyone |
| `Kicked`, `Banned` | `KICKED`, `BANNED` | `"kicked"`, `"banned"` | The host removed this player. `message` is what it said |
| `Full` | `FULL` | `"full"` | The match is full |
| `Closed` | `CLOSED` | `"closed"` | The host closed the match to new players |
| `Denied` | `DENIED` | `"denied"` | The check refused the player. `message` is what it said |

Joining from a match this machine plays by itself leaves that one first, which is heard as a leave of its own.

## Good to know

- **One account in one run of the game.** A game that was in a match as one account, and tries that same match as
  another, is denied until the game starts again.
- Only the proof is encrypted on a plain UDP connection, not the match. The check proves the player to the host, and
  doesn't prove the host to the player.

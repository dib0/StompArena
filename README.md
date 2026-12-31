# Stomp Arena

An original stomp arena party game for one to four players, made with Godot 4.6.
Round little "puffs" jump on each other's heads in arenas that wrap around on
all sides.

This repository used to hold the start of a C# port of an existing fan game.
That code is gone. Stomp Arena is written from scratch: its own name, characters,
arenas, art (all drawn in code, lit by shaders) and sound (synthesised by
`tools/make_audio.py`).
Nothing was taken from another game, which is what makes the MIT license possible.

## Play

Open the folder in Godot 4.6 and press F5, or use the web build (see below).

- Land on another puff's head to stomp it.
- Hit a ribbon crate from below and a power-up hops out and drops to the floor:
  seeds to throw, a feather for an extra jump, a thorn cap that turns a stomp
  around, or zoom for speed.
- Hitting a block from below knocks out whoever stands on it.
- Down + jump drops through thin platforms. Thorns knock you out.

| Player | Move | Jump | Down | Throw |
| --- | --- | --- | --- | --- |
| WASD | A / D | W or Space | S | F or Q |
| Arrows | Left / Right | Up | Down | / . , Shift, Ctrl or Enter |
| IJKL | J / L | I | K | O or U |
| Gamepad | stick or d-pad | A | down | X or B |

Every puff has its own look and voice. The music gains an extra layer at
match point, and a match ends on a podium.

Throwing only works while you carry seeds from a crate (the dots above your
puff); without them the game tells you so. Esc pauses. Touch screens get
on-screen buttons.

Modes: Last Puff Standing (lives), Stomp Race, Gem Grab and Time Attack.
Empty seats can be filled with computer players, set to Easy, Normal or Hard:

- Easy: dawdles, hesitates, forgets the way and never sees you coming.
- Normal: finds its way around the arena and dodges some of the time.
- Hard: plans routes, leads its jumps, goes for power-ups, knocks blocks out
  from under you and stays away from thorn caps.

## Play online

One player creates a room and sends the others the invite link (web build) or
the five-letter room code. Up to four people fit in a room; the host can seat
computer players in the empty seats and picks arena, mode and goal.

Online play needs the room server, a single Python file with no dependencies.
It relays messages between the players of a room and can serve the web build
too, so one process is the whole thing:

    godot --headless --path . --export-release Web build/web/index.html
    python3 server/relay.py --web build/web --port 8765

Then open `http://localhost:8765`. The game looks for the room server at the
address the page came from (`/ws`), so nothing has to be filled in. Hosted
somewhere else? Put the address in the "Room server" field; the invite link
carries it along.

With Docker (after the export above):

    docker build -t stomparena .
    docker run -p 8765:8765 stomparena

For real use put it behind a reverse proxy with TLS (browsers require `wss://`
on an `https://` page) and start it with `--trust-proxy` and, if you like,
`--origin https://your.site` to refuse connections from other pages.

How it works: every player's own device moves their puff and reports where it
is thirty times a second, so your own movement never waits for the network.
The host's device keeps the rules: it decides stomps, pick-ups and scores and
sends the outcome to everyone. If a guest drops out, a computer player takes
over their puff. If the host leaves, the room closes.

Limits worth knowing: there is no account system, a room code is all it takes
to join, and the host's device is trusted with the rules. Good for playing
with friends, not for ranked play.

## Build the web version

    godot --headless --path . --export-release Web build/web/index.html

The export has threads turned off, so any static web server can host it.

## Project layout

- `scripts/cfg.gd`: settings and match setup (autoload `Cfg`).
- `scripts/arenas.gd`: the arenas as text, mirrored left to right.
- `scripts/art.gd`: drawing of puffs, tiles, pick-ups and the menu theme.
- `scripts/fx.gd`: the animated sky shader, the additive light layer and the
  full-screen finish (lens fringe, vignette, impact punch).
- `scripts/puff.gd`: one player and its movement.
- `scripts/bot.gd`: computer players and what the difficulty levels change.
- `scripts/nav.gd`: their route finding. Links between places are found by
  trying jumps and drops with the real movement code.
- `scripts/game.gd`: a match: rules, events, drawing.
- `scripts/ui.gd`, `scripts/main.gd`: menus and screen switching.
- `scripts/sfx.gd`, `tools/make_audio.py`: sound. The tool needs numpy and
  ffmpeg and writes `assets/audio`; run it again after changing a sound.
- `scripts/net.gd`: connection to the room server (autoload `Net`).
- `server/relay.py`: the room server.

## Test

    godot --headless --path . -- --selftest

plays computer-only matches in every arena and mode and fails when one does
not finish. `-- --skilltest` plays the difficulty levels against each other
and prints the stomps of each side; a harder level should win.
`-- --demo` starts a computer-only match to look at (`--arena=N` picks one).

Online play can be tested without people. With the room server running:

    godot --headless --path . -- --server=ws://127.0.0.1:8765/ws --nettest=host:2
    godot --headless --path . -- --server=ws://127.0.0.1:8765/ws --nettest=CODE

The first prints the room code, the second joins it. Both play a short match
with computer-controlled puffs and print the result, which should be the same.

## License

MIT, see `LICENSE`.

## Android

With the Android export templates, an Android SDK and a Java 17 path set in
the Godot editor settings:

    godot --headless --path . --export-debug Android build/android/StompArena.apk

The app is landscape with on-screen buttons; the back button opens the match
menu. For online play, fill in the address of a room server on the Online
screen.

# Furby x Grindworks

A Grindworks mod that turns a **Furby Connect** into a furry little status
display for your run. It connects over Bluetooth LE, watches the game, and
makes the Furby react to laff, species, Gags, items, Cog battles and the other
Toons in your multiplayer session.

This is a GDScript port of
[Furby-Connect-Toontown-Rewritten](https://github.com/Meowmers45/Furby-Connect-Toontown-Rewritten),
adapted so that everything that used to come from the Toontown Rewritten API
or its Companion App now comes from the running Grindworks game.

## Features

- **Live Grindworks reactions** - laff thresholds, sad/full-heal sequences,
  species easter eggs, Gag use, item use, Cog battles and multiplayer joins.
- **Bluetooth LE** through the bundled GDBLE GDExtension (`addons/gdble`),
  with scan, connect, keepalive, DLC slot reads and action packets.
- **DLC-aware personality mode** - reads all 14 DLC slots, finds
  `SWAPOFWA.DLC`, and only unlocks personality switching when it is installed.
- **Personality follows your jellybeans** - one personality step per 50
  jellybeans by default, or fixed jellybean bands. Manual personality buttons
  included.
- **Local control panel** - the bridge serves the same kind of panel the
  original app did, at `http://127.0.0.1:8764` (press `F9` in game).
- **Several Furbies at once** - connect more than one; reactions are dealt
  round-robin in connection order, one Furby per reaction.
- **Pause-safe** - the Bluetooth keepalive, reaction queue and panel keep
  running while the game is paused.
- **Reaction booth** - every event has a dropdown of voices/gestures plus a
  custom four-byte action code, and a Test button.
- **Safe demo mode** - a simulated Furby, so the panel works without hardware.
- **Antenna controller** - the Furby antenna joystick presses the game's
  movement actions, and the tongue jumps.

## Multiple Furbies

Connect as many Furbies as you like from the panel. The first one connected
gets the first reaction, the second gets the next, and so on; when the list
wraps around it starts again at the Furby that has been connected longest.
Every reaction is sent to exactly one Furby. Each Furby keeps its own DLC
slots, active slot and personality, and the personality-follow setting applies
to every connected Furby that has SWAPOFWA.DLC.

Species easter eggs only play on a Furby that is still in the Base
personality, and only one Furby receives the reaction. The antenna controller
uses the first connected Furby.

## Requirements

- Grindworks with the bundled ModLoader.
- The `addons/gdble` GDExtension (included). Open the project once in the
  Godot editor so the extension is registered, or run the game from the editor.
- Bluetooth LE hardware for a real Furby. Demo mode needs nothing.

## Install / build

The ModLoader in this project loads mods from `mods/*.zip`, so the mod is
shipped as a zip built from this folder:

```bash
python3 tools/build_furby_connect_mod.py
```

That writes `mods/Meowmers45-FurbyConnectToontown.zip` with the required
`mods-unpacked/Meowmers45-FurbyConnectToontown/...` layout. Launch the game and
press **F9** once a run starts (or any time) to open the control panel.

## Turning reactions into Grindworks events

| Original Toontown Rewritten event | Grindworks equivalent |
| --- | --- |
| Population rises / falls | Another Toon joins or leaves your multiplayer session |
| New Cog invasion | A Cog battle starts |
| Enter a Cog area | A Cog battle starts (scared voice is one of the choices) |
| Leave a Cog area | The Cog battle ends |
| Toon species | Your Toon's species (Mouse/Cat/other easter eggs) |
| Laff health events | `stats.hp` / `stats.max_hp` transitions |
| Gag used | `BattleService.s_action_started` for a `ToonAttack` used by you |
| Reward used | `ItemService.s_item_applied` for your Toon |
| Cog suit level up, districts, Silly Meter | Not present in Grindworks, removed |
| Personality follows population | Personality follows your jellybean count |

## Settings

Settings live in `user://furby_connect/config.json`. Everything in the panel is
saved there: connection preferences, reaction cooldown, session-player
threshold, personality mapping/cycle size, the antenna controller and every
chosen reaction action.

## How it is wired

| Path | Responsibility |
| --- | --- |
| `scripts/furby_protocol.gd` | BLE UUIDs, action and DLC packets, sensor packets |
| `scripts/furby_ble_transport.gd` | GDBLE transport, keepalive, DLC reads, actions |
| `scripts/furby_demo_transport.gd` | Hardware-free simulated Furby |
| `scripts/furby_game.gd` | Reads the running game (player, laff, jellybeans, floor, session, battles, Gags, items) |
| `scripts/furby_service.gd` | Reaction decisions, pacing, personality, state |
| `scripts/furby_panel_server.gd` | Local HTTP + Server-Sent Events panel/API |
| `scripts/furby_reactions.gd` | Event catalogue and selectable action codes |
| `web/` | The control panel itself |

## Limitations

- A Furby Connect accepts one BLE connection at a time; close the official app,
  PyFluff or any other Bluetooth tool first.
- macOS may ask for Bluetooth permission. If the adapter cannot start, the
  panel reports it and demo mode remains available.
- Reactions are not host-authoritative for multiplayer; each player runs their
  own bridge, so each Furby reacts to its own game.
- The bundled GDBLE libraries cover macOS (arm64/x86_64), Windows and Linux.
  Android export is not configured.

## Credits and licences

- Original app: [Furby-Connect-Toontown-Rewritten](https://github.com/Meowmers45/Furby-Connect-Toontown-Rewritten)
  (MIT). The reaction catalogue, action codes and protocol behaviour come from
  that project. Its licence is kept in `third_party/`.
- Furby Connect protocol reverse engineering:
  [bluefluff](https://github.com/Jeija/bluefluff) and
  [PyFluff](https://github.com/martinwoodward/PyFluff).
- Bluetooth LE GDExtension: [GDBLE](https://github.com/Fantety/GDBLE) (MIT),
  vendored in `addons/gdble`.
- Furby is a trademark of Hasbro. This mod is unofficial and is not affiliated
  with or endorsed by Hasbro or the Grindworks team.

See `THIRD_PARTY_NOTICES.md` for the full notices.

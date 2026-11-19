# AddonTraffic

A World of Warcraft 3.3.5a addon that shows the addon messages your addons send and receive: which addon sent
them, how many go out within one second, and what was sent just before the server muted your chat.

## Why

Addons talk to each other with hidden addon messages. AzerothCore servers count every addon message a character
sends, from all of its addons together, and mute the character's chat when too many reach the server within the
same second. AzerothCore's default limit is 100 a second; some servers set it much lower, or count per minute
instead (100 a minute, say). When it happens,
typing in chat answers "You must wait ... before speaking again", and nothing says which addon caused it.

AddonTraffic answers that for players, and gives addon authors a way to check how chatty their addon is.

## Features

- **Addons:** every prefix seen, with the addon that sent it, messages sent and received, the busiest second and
  minute, bytes sent and when it last sent.
- **Messages:** the last 500 messages in and out, with their channel, player and text.
- **Mutes:** when the server says to wait before speaking again, AddonTraffic saves what was sent in the 15 seconds
  before (the minute before when warning per minute): how many messages, the busiest second, typed chat lines, and
  the addons that sent the most. The last 20 reports are kept between sessions.
- **Live counts:** messages sent in the last second and minute, the busiest second and minute this session, and
  totals.
- **Chat warning:** a line in chat when your addons send a set number of messages within one second or one minute
  (10 a second unless you change it), at most every 30 seconds. Pick the one your server counts by.

## Installation

1. Download the [latest release](https://github.com/iExpulsion/AddonTraffic/releases/latest).
2. Extract the `!AddonTraffic` folder into `World of Warcraft\Interface\AddOns`.
3. Restart the game, or log out to the character screen and back in.

## Use

Type `/traffic` (or `/addontraffic`) to show or hide the window.

| Command | Does |
| --- | --- |
| `/traffic addons`, `messages`, `mutes` | Opens that tab |
| `/traffic warn <n> [second \| minute]` | Warns at n messages within one second or minute |
| `/traffic chat` | Turns the chat warning on or off |
| `/traffic reset` | Clears this session's counts and messages |
| `/traffic clearmutes` | Deletes the saved mute reports |

## How It Works

- **Sends** are seen by hooking `SendAddonMessage`. The folder starts with `!` so the addon loads before the others:
  an addon that keeps its own copy of `SendAddonMessage` when it loads would otherwise go unseen.
- **The sending addon** comes from the call stack: the first addon file that isn't inside a library. A message a
  library such as ChatThrottleLib sends later from its queue keeps the addon its prefix was last sent by.
- **Replaced functions:** some addons put their own function in place of `SendAddonMessage` (to count messages, say)
  and call the original from it, so every later caller's stack runs through them. Once everything has loaded,
  AddonTraffic hooks the function again on top, sees each call before the replacement does, and credits the real
  caller. It also learns the replacement's line in the stack and skips it from then on.
- **Received** messages come from `CHAT_MSG_ADDON`. Your own guild, party and raid messages echoed back to you aren't
  counted again.
- **The busiest second** is the most messages within any rolling second, and the busiest minute within any rolling
  minute. The server counts by its own clock, which an addon can't see, so no server second or minute can hold more
  than these.
- **Mutes:** the server only says you're muted when you next type in chat, which can be seconds after the burst that
  caused it. That's why each report covers the 15 seconds before.

Counts start fresh each session. Only the settings, window position and mute reports are saved.

## Requirements

- WoW 3.3.5a (Interface 30300).
- To run the tests: Python 3 and [lupa](https://pypi.org/project/lupa/).

```bash
py -I -X utf8 test/run.py
```

## License

[MIT](LICENSE). The window uses [MaterialCraftUI](https://github.com/iExpulsion/MaterialCraftUI), vendored in
`!AddonTraffic/UI/Style.lua` (`tools/sync_style.py` updates it).

# wotlk-macro-conditionals

Extended macro conditionals for World of Warcraft 3.3.5a (WotLK). Adds health,
resource, cooldown, aura and targeting conditions to the macro language, so a
full DPS priority list fits in one ordinary macro.

Installs into the game as **MacroDSL** — `/mcast` to use it, `/mdsl` to check
on it.

```
/mcast [energy<40]Tiger;[cd:Tiger>15]Berserk;[cp>0,nobuff]Savage Roar;[buff:Clearcasting]Shred;[cp=5,nodebuff]Rip;[nodebuff]Rake;[nodebuff]Mangle (Cat);[reserve:Savage Roar/Rip/Rake/Mangle (Cat)]Shred
```

That is the complete WotLK feral cat rotation — energy pooling and all — in 200
characters, inside the stock 255-character limit, in a normal macro slot.

Bear weaving and the AoE rotations are in
**[docs/examples.md](docs/examples.md)**.

## What it does

You already write `/cast [c1] A; [c2] B; C` — "cast the first one whose
conditions are met". That's a priority list. This keeps that exact grammar and
gives you far more to put in the brackets: health, energy, mana, cooldowns,
buffs, debuffs, combo points, and picking a target by rule instead of by name.

Your existing `/cast` macros are untouched.

Three things it decides for you, because they're what a priority list already
means:

- **A spell on cooldown is skipped** and the next clause tried, so you never
  write "if it's ready". `[force]` opts out.
- **If you can't afford a spell the button does nothing**, rather than dropping
  to something cheaper — that's how you pool energy. `[nopool]` opts out.
- **Anything it doesn't recognise goes back to Blizzard**, so `mod:`, `stance:`,
  `harm`, `combat` and friends behave exactly as they always did.

Full language reference in [docs/language.md](docs/language.md).

## What it cannot do

**One cast per keypress.** That's enforced deep in the game and isn't touched
here. The button picks the right spell each time you press it; it never fires on
its own. A one-button rotation still means pressing at your normal rate.

It also can't do anything the server would refuse — every cast goes out as an
ordinary cast and gets the ordinary checks, so it opens no exploit surface.

## Installing

One command, and Python 3 is the only thing you need installed:

```bash
python3 install.py "/path/to/World of Warcraft"
```

It patches the client's interface check, takes the two files it needs out of
the game's own archives, adds MacroDSL to them, and writes the result back as a
patch archive. `--uninstall` puts it all back. Details, Windows commands and
troubleshooting in **[docs/INSTALL.md](docs/INSTALL.md)**.

Because it requires patching `Wow.exe`, this is built for a **private 3.3.5a
server** where whoever runs it controls the client. It is not something you can
hand to someone on an untouched installation, and it has no application to any
live Blizzard service.

## Documentation

| | |
|---|---|
| [docs/INSTALL.md](docs/INSTALL.md) | installing it, step by step |
| [docs/language.md](docs/language.md) | the grammar and every condition |
| [docs/examples.md](docs/examples.md) | feral single target, AoE and bear weaving, plus simpler patterns |
| [docs/TECHNICAL_DETAILS.md](docs/TECHNICAL_DETAILS.md) | how it works inside, and why each choice was made |

## Status

**Working end to end on a live 3.3.5a client.** Casting, conditions, spell
resolution, and action-button icon and cooldown tracking are all confirmed in
game, as is the one client behaviour bear weaving rests on — that energy keeps
regenerating while you're in Dire Bear Form
([details](docs/TECHNICAL_DETAILS.md#energy-in-bear-form)).

`lua5.1 tools/test.lua` runs 51 cases over the decision logic with no client
involved.

## For developers

```
install.py                   the installer: does every step, --check, --uninstall
src/Interface/FrameXML/      the engine, one file per concern
tools/mpq.py                 read and write MPQ archives, stdlib only
tools/wow_exe_patch.py       the interface signature bypass, as a byte table
tools/framexml_patch.py      the two edits made to the client's own files
tools/make-dev-addon.sh      dev harness for fast iteration (cannot cast)
tools/test.lua               headless test suite, runs under plain lua5.1
```

This repository contains no Blizzard code and no third-party code. The two
client files it edits are read out of your own installation, edited in memory
and written straight into the patch archive; the binary patch is six byte edits
applied to your own copy of `Wow.exe`, which is backed up first.

`tools/mpq.py` is deliberately narrow — it reads the zlib-compressed, sectored
files a 3.3.5a locale archive actually holds and writes stored-uncompressed
ones, and raises on anything else rather than guessing. Its reader is checked
against 120 random files from `locale-enUS.MPQ`, and the archive it writes is
byte-for-byte the same content as the one this project used to build with
`smpq`.

Several of the design decisions here are not the obvious ones — casting goes
through a new `/mcast` command rather than a `/cast` override, action-button
icons come from post-hooking the action-slot API rather than `GetMacroSpell`,
and the client's signature check on its interface files means a binary patch is
required before any Lua change can load at all.
[docs/TECHNICAL_DETAILS.md](docs/TECHNICAL_DETAILS.md) records the reasoning
behind each, with file and line references. Read it before changing anything.

## License

MIT — see [LICENSE](LICENSE), which also spells out what is *not* covered
(Blizzard's files, including the executable this patches).

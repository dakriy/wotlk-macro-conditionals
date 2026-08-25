# wotlk-macro-conditionals

Extended macro conditionals for World of Warcraft 3.3.5a (WotLK). Adds health,
resource, cooldown, aura and targeting conditions to the macro language, so a
full DPS priority list fits in one ordinary macro.

Installs into the game as **MacroDSL** — `/mcast` to use it, `/mdsl` to check
on it.

```
/mcast [energy<40]Tiger;[cd:Tiger>15]Berserk;[cp>0,nobuff]Savage Roar;[buff:Clearcasting]Shred;[cp=5,nodebuff]Rip;[nodebuff]Rake;[nodebuff]Mangle (Cat);[reserve:Savage Roar/Rip/Rake/Mangle (Cat)]Shred
```

The complete WotLK feral cat rotation, energy pooling and all, in 200 of the
stock 255 characters. An ordinary macro in an ordinary macro slot.

Bear weaving and the AoE rotations are in
**[docs/examples.md](docs/examples.md)**.

## What it does

You already write `/cast [c1] A; [c2] B; C` — "cast the first one whose
conditions are met". That's a priority list. This keeps the grammar and gives
you more to put in the brackets: health, energy, mana, cooldowns, buffs,
debuffs, combo points, and picking a target by rule instead of by name.

Your existing `/cast` macros are untouched.

Three things it decides for you, because a priority list already implies them:

- **A spell on cooldown is skipped** and the next clause tried, so you never
  write "if it's ready". `[force]` opts out.
- **If you can't afford a spell the button does nothing** rather than dropping
  to something cheaper. That's how you pool energy. `[nopool]` opts out.
- **Anything unrecognised goes back to Blizzard**, so `mod:`, `stance:`,
  `harm` and `combat` behave as they always did.

Full reference in [docs/language.md](docs/language.md).

## What it cannot do

**One cast per keypress.** That's enforced deep in the game and isn't touched
here. The button picks the right spell each time you press it; it never fires on
its own. A one-button rotation still means pressing at your normal rate.

Nor can it do anything the server would refuse. Every cast goes out as an
ordinary cast and gets the ordinary checks, so it opens no exploit surface.

## Installing

One command, and Python 3 is the only thing you need installed:

```bash
python3 install.py "/path/to/World of Warcraft"
```

It switches off the client's interface check, pulls the two files it needs from
the game's archives, adds MacroDSL, and writes the result back as a patch
archive. `--uninstall` puts it all back. Windows commands and troubleshooting in
**[docs/INSTALL.md](docs/INSTALL.md)**.

It patches `Wow.exe`, so it's built for a **private 3.3.5a server** where you
control the client. You can't hand it to someone on an untouched install, and it
has no application to any live Blizzard service.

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
game. So is the client behaviour bear weaving rests on: energy keeps regenerating
while you're in Dire Bear Form
([details](docs/TECHNICAL_DETAILS.md#energy-in-bear-form)).

`lua5.1 tools/test.lua` runs 96 cases over the decision logic with no client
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

No Blizzard code and no third-party code is in this repository. The two client
files it edits are read from your own installation, edited in memory, and written
into the patch archive. The binary patch is six byte edits to your own `Wow.exe`,
backed up first.

`tools/mpq.py` is deliberately narrow. It reads the zlib-compressed, sectored
files a 3.3.5a locale archive actually holds, writes stored-uncompressed ones,
and raises on anything else rather than guessing. Its reader is checked against
120 random files from `locale-enUS.MPQ`, and the archive it writes matches what
this project used to build with `smpq`, byte for byte.

Several design decisions here are not the obvious ones:

- casting goes through a new `/mcast` command, not a `/cast` override
- action-button icons come from post-hooking the action-slot API, not
  `GetMacroSpell`
- the client signature-checks its interface files, so a binary patch is required
  before any Lua change can load at all

[docs/TECHNICAL_DETAILS.md](docs/TECHNICAL_DETAILS.md) has the reasoning for
each, with file and line references. Read it before changing anything.

## License

MIT — see [LICENSE](LICENSE), which also spells out what is *not* covered:
Blizzard's files, including the executable this patches.

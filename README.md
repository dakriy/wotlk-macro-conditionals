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

You already write macros like `/cast [c1] A; [c2] B; C`, which means "cast the
first one whose conditions are met". That is a priority list. This project
keeps that exact grammar and just gives you far more to put in the brackets:
health, energy, mana, cooldowns, buffs, debuffs, combo points, and picking a
target by a rule instead of by name.

Your existing `/cast` macros are untouched and keep working as they always did.

Some things it decides for you, because they are what a priority list already
means:

- **A spell on cooldown is skipped**, and the next clause is tried. You don't
  have to write "if it's ready" on every line. Add `[force]` if you want the
  old behaviour.
- **If you can't afford a spell, the button does nothing** rather than dropping
  down to a cheaper one. That is how you pool energy: keep pressing, and the
  press where you can finally afford it fires it. A feral short on energy for
  Rake should wait for Rake, not spend it on Shred. Add `[nopool]` to opt out.
- **Anything it doesn't recognise is handed back to Blizzard**, so `mod:`,
  `stance:`, `harm`, `combat`, `equipped:` and friends all behave exactly as
  they normally do.
- **You name spells by exact name, unique prefix, or spell ID.** Write the
  full name when it fits; reach for a prefix or an ID when you need the
  characters. `Tiger` finds Tiger's Fury. Prefixes are rejected rather than
  guessed at when they're ambiguous — `Mangle` matches Cat and Bear, `Savage`
  matches Savage Roar and the Savage Defense passive — so those are spelled
  out above. A near-miss mid-fight is a wipe, not a typo. `/mdsl check`
  settles any of it before you find out the hard way.

## What it cannot do

**One cast per keypress.** That's enforced deep in the game and isn't touched
here. The button picks the right spell every time you press it; it does not
fire spells on its own. A one-button rotation still means pressing at your
normal rate, and there's no queuing or unattended play.

It also can't do anything the server would refuse. Every cast goes out as an
ordinary cast and gets the ordinary server-side checks, so it opens no exploit
surface. Someone without it installed simply has no `/mcast` command.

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
| [docs/syntax.md](docs/syntax.md) | the language |
| [docs/conditions.md](docs/conditions.md) | every condition |
| [docs/examples.md](docs/examples.md) | the feral rotations — single target, AoE, bear weaving — and simpler patterns |
| [docs/TECHNICAL_DETAILS.md](docs/TECHNICAL_DETAILS.md) | how it works inside, and why each choice was made |

## Status

**Working end to end on a live 3.3.5a client.** Casting, conditions, spell
resolution, and action-button icon and cooldown tracking are all confirmed in
game.

The one client behaviour the bear-weaving examples depend on — that energy
keeps regenerating, and stays readable, while you are in Dire Bear Form — is
confirmed too. See *Energy in bear form* in
[docs/TECHNICAL_DETAILS.md](docs/TECHNICAL_DETAILS.md).

The decision logic is tested on its own — `lua5.1 tools/test.lua` runs 51 cases
covering the feral rotation and the core semantics with no client involved.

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

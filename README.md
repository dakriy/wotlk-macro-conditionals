# wotlk-macro-conditionals

Extended macro conditionals for World of Warcraft 3.3.5a (WotLK). Adds health,
resource, cooldown, aura and predicate-targeting conditions to the macro
language, so a full DPS priority list fits in one ordinary macro.

Installs as **MacroDSL** in game — `/mcast` to use it, `/mdsl` to debug it.

```
/mcast [energy<40]Tiger;[cd:Tiger>15]Berserk;[cp>0,nobuff]Savage;[buff:Clearcast]Shred;[cp=5,nodebuff]Rip;[nodebuff]Rake;[nodebuff]48566;[reserve:Savage/Rip/Rake/48566]Shred
```

That is the complete WotLK feral cat rotation — pooling and all — in 173
characters, inside the stock 255-character limit, in a normal macro slot.

## How it works

The macro **grammar is Blizzard's, unchanged**. `/cast [c1] A; [c2] B; C`
already means "first clause whose conditions pass wins", which is a priority
list. This project reuses that grammar verbatim and only adds condition tokens.

The code ships as **FrameXML, not an addon**. That distinction is the whole
project. Taint blocks an addon from choosing a spell based on game state and
then casting it — the protected-function rule exists precisely to prevent this.
Code loaded through `FrameXML.toc` is untainted, so it may call
`CastSpellByName` with whatever it decides.

It registers a new command, **`/mcast`**, in `SecureCmdList` — the file-local
table in `ChatFrame.lua` that addons cannot write to. That locality is the
point: the global `SlashCmdList` is addon-writable, and merely iterating it to
find a command taints the execution path and gets the cast refused. Registering
there was tried, and failed exactly that way. Ordinary `/cast` macros are
untouched.

Installing therefore requires two client changes, both covered in
[docs/INSTALL.md](docs/INSTALL.md):

1. **A one-time binary patch.** A stock client signature-checks its interface
   files and refuses to start if any differ.
   [Project Reforged's patcher](https://github.com/Stormhand-dev/WoW-3.3.5-Patcher---Project-Reforged)
   removes that check.
2. **A patch MPQ** carrying the eight engine modules plus lightly edited copies
   of `FrameXML.toc` and `ChatFrame.lua`.

No Blizzard file is modified in place — the edited copies live only inside the
patch archive. Deleting it fully reverts.

## Scope

Built for a **private 3.3.5a server** where the operator controls the client
build. It requires patching `Wow.exe`, so it is not something you can hand to
someone on an unmodified installation, and it has no application to any live
Blizzard service.

This repository contains no Blizzard code. The two client files it modifies are
generated locally from your own installation and are gitignored; the binary
patch is performed by a separate third-party tool.

## What it cannot do

**One cast per keypress.** This is enforced in the client binary and is not
touched here. The button chooses the right spell each press; it does not fire
spells on a timer. A one-button rotation still means pressing at your GCD rate.

Everything else follows from that: no queuing during the GCD, no automation
while unattended.

It also cannot exceed anything the server would refuse. Every cast still goes
out as a normal `CMSG_CAST_SPELL` and gets normal server-side validation, so
this opens no exploit surface — a player without the patch simply has macros
that do nothing, not a disadvantage anyone needs to police.

## Design decisions worth knowing before you read the code

**Cooldown skip is on by default.** A clause whose conditions pass but whose
spell is on cooldown falls through. This is what "priority list" already means,
and it removes a `[ready:X]` token from almost every line. Opt out with
`[force]`.

**Pooling is on by default.** A clause whose conditions pass but whose spell is
unaffordable stops evaluation and casts *nothing*, rather than falling through.
This is how "pool energy first if needed" is expressed: the button does nothing,
the player keeps pressing, and the press where the resource crosses the
threshold fires the ability. Falling through would be actively wrong — a feral
short on energy for Rake must wait for Rake, not spend it on Shred. Opt out with
`[nopool]`.

**Unrecognised conditions are delegated to Blizzard.** `mod:`, `stance:`,
`harm`, `combat`, `equipped:` and the rest are handed to `SecureCmdOptionParse`
rather than reimplemented, so they stay exactly correct.

**`/mcast`, not a hijacked `/cast`.** Ordinary macros are untouched and keep
working exactly as before.

**Spell IDs, exact names, or unique prefixes — no alias table.** IDs cover
every case an alias would, without a second naming scheme to persist and keep
in sync, and prefix matching runs against the player's own localized spellbook
so it works on every locale for free. `Tiger` finds Tiger's Fury; `Mangle` is
ambiguous and is rejected, so you write `48566`.

**No fuzzy matching.** Edit-distance is the one strategy that fails silently and
in the worst place — mid-fight, having picked a spell you did not mean. `Mangle`
resolving to Mangle (Bear) instead of Mangle (Cat) is a wipe, not a typo.
Ambiguity is a hard error, reported at authoring time.

## Layout

```
src/Interface/FrameXML/      the engine, one file per concern
  (FrameXML.toc, ChatFrame.lua are generated from YOUR client — gitignored)
tools/check-interface-patch.py  confirm the Wow.exe patch took
tools/prepare-framexml.py    patch your client's FrameXML.toc + ChatFrame.lua
tools/build-mpq.sh           package src/ into a patch archive
tools/make-dev-addon.sh      dev harness for fast iteration (cannot cast)
tools/test.lua               headless test suite, runs under plain lua5.1
docs/INSTALL.md              full install, including the binary patch
docs/syntax.md               the language
docs/conditions.md           every condition
docs/examples.md             the feral rotation and simpler patterns
docs/TECHNICAL_DETAILS.md    how it works, and why each design choice was made
```

## Status

**Working end to end on a live 3.3.5a client.** Casting, conditions, spell
resolution, and action-button icon/cooldown tracking all confirmed in game.

The decision logic is tested independently — `lua5.1 tools/test.lua` runs 31
cases covering the feral rotation and the core semantics against stubbed APIs,
with no client involved.

A few of the design decisions here are not the obvious ones: casting goes
through a new `/mcast` command rather than a `/cast` override, action-button
icons are driven by post-hooking the action-slot API rather than
`GetMacroSpell`, and the client's FrameXML signature check means a binary
patch is required before any of the Lua changes can load at all.
`docs/TECHNICAL_DETAILS.md` records the reasoning behind each of these, with
file and line references — it is the most useful document here if you plan to
change anything.

## Getting started

```bash
lua5.1 tools/test.lua                       # 1. confirm the logic
#    2. patch Wow.exe  (required — see INSTALL.md)
#    3. extract FrameXML.toc + ChatFrame.lua from your client
./tools/prepare-framexml.py <extracted dir>  # 4. patch those two files
./tools/build-mpq.sh                         # 5. package
cp build/patch-enUS-4.MPQ "<WoW>/Data/enUS/" # 6. install
```

Full walkthrough, including the binary patch, in
[docs/INSTALL.md](docs/INSTALL.md).

## License

MIT — see [LICENSE](LICENSE), which also spells out what is *not* covered
(Blizzard's files, and the third-party patcher).

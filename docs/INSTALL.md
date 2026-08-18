# Installing

wotlk-macro-conditionals installs into the client as **MacroDSL** — that is the
Lua namespace, the `/mdsl` command and the `MacroDSL_*.lua` module names. The
repository name describes what it is; the in-game name is what you type.

Verified working on WoW 3.3.5a enUS build 12340.

Two things get modified, and both are required:

| What | Why |
|---|---|
| `Wow.exe` | the client signature-checks its interface files and **refuses to start** if any differ |
| `FrameXML.toc` + `ChatFrame.lua` | our modules must load, and `/mcast` must register on the secure command path |

There is no configuration-only or addon-only install. An addon physically
cannot do this — see [why](#why-not-an-addon) at the bottom.

---

## 0. Confirm the logic — no client needed

```bash
lua5.1 tools/test.lua
```

25 cases covering the feral priority list and the core semantics against
stubbed APIs. If this fails, nothing downstream is worth attempting.

---

## 1. Patch the client binary

**Required.** Without it the client dies on the loading screen with *"Your game
interface files are corrupt"* — see `TECHNICAL_DETAILS.md`, "The client
signature-checks FrameXML".

Confirm your build first; the patcher is enUS build 12340 only:

```bash
strings -n 4 "<WoW>/Wow.exe" | grep -xE "12340|3\.3\.5"
```

Both should appear, adjacent, near `RELEASE_BUILD`.

Use [Project Reforged's patcher](https://github.com/Stormhand-dev/WoW-3.3.5-Patcher---Project-Reforged).
Only `patch-004` is needed; its other patches are unrelated (RAM limit, mouse
smoothing). Following that project's own README:

```bash
# 1. put Wow.exe next to the patcher files
cd WoW-3.3.5-Patcher---Project-Reforged/extracted
cp "<WoW>/Wow.exe" .

# 2. run it (wine on Linux)
WINEDEBUG=-all wine cmd /c patch-004-allow_interface_edit.bat

# 3. back up the original, then install the patched copy
cp "<WoW>/Wow.exe" "<WoW>/Wow.exe.orig"
cp Wow.exe "<WoW>/Wow.exe"
```

**The patcher prints `Error: Pattern not found` on every line even when it
succeeds** — it appears to rescan after replacing. Ignore its output entirely
and check the bytes:

```bash
cmp -l "<WoW>/Wow.exe.orig" "<WoW>/Wow.exe" | wc -l    # expect 12
```

Twelve bytes across six sites. The patch forces the interface signature
comparison to always report a match (`mov eax,1` → `mov eax,3`, plus two
conditional jumps made unconditional); `3` is the success index in the caller's
`cmp eax,3 / jmp [eax*4+...]` switch at `0x52abd9`.

One of the seven patterns (`00 A1 26`) finds nothing on a pristine executable.
That is expected — per the patcher's README it detects an older patch from a
different tool.

To revert: restore `Wow.exe.orig`.

---

## 2. Extract FrameXML from your client

FrameXML lives in the **locale** archives, and later patch archives win:

```
Data/<locale>/locale-<locale>.MPQ
Data/<locale>/patch-<locale>.MPQ
Data/<locale>/patch-<locale>-2.MPQ
Data/<locale>/patch-<locale>-3.MPQ     <- highest wins
```

Pull out at least `Interface\FrameXML\FrameXML.toc` and
`Interface\FrameXML\ChatFrame.lua` with Ladik's MPQEditor, StormLib, or any MPQ
reader. Take each from the **highest-numbered archive that contains it**.

Blizzard's originals are never shipped in this repo — extract your own.

---

## 3. Prepare the two patched files

```bash
./tools/prepare-framexml.py /path/to/extracted/Interface/FrameXML
```

Writes into `src/Interface/FrameXML/`:

- **`FrameXML.toc`** — eight `MacroDSL_*.lua` lines appended so our code loads
  last, after everything it hooks.
- **`ChatFrame.lua`** — 12 lines registering `/mcast` and `/mc` in
  `SecureCmdList`, inserted right after Blizzard's own `/cast` registration and
  well before the loop that hashes it into `hash_SecureCmdList`.

Line endings are preserved, the anchor must match exactly once (it fails loudly
on a different build), and it refuses to run twice on the same file.

---

## 4. Build and install

```bash
./tools/build-mpq.sh
cp build/patch-enUS-4.MPQ "<WoW>/Data/enUS/"
```

Needs `smpq` (Arch: AUR) or MPQEditor. Produces an MPQ **v2** archive with
backslash internal paths, matching Blizzard's own.

Patch archives load ascending — `patch-<locale>-4` through `-9`, then `-A`
through `-Z` — with later winning. **Do not leave a gap**: the stock chain ends
at `-3`, so use `-4`.

**Delete the development addon if you ever installed it:**

```bash
rm -rf "<WoW>/Interface/AddOns/MacroDSLDev"
```

Addons load *after* FrameXML, so leaving it installed shadows the engine with a
tainted copy. Everything still looks loaded — `/mdsl` answers, action button
icons update — but casting silently stops. The engine now detects this and says
so, but the folder should not be there.

---

## 5. Verify in game

```
/mdsl                                        engine loaded?
/mdsl check Icy                              resolves to Icy Touch
/mdsl check Death                            reports an ambiguity, naming each match
/mcast Icy Touch                             casts?
/mcast [runicpower>=40]Death Coil;Icy Touch  condition drives the choice?
```

Then put a `/mcast` line in a macro on an action bar — the icon should track the
ability the next press will use, with its cooldown sweep.

`/mdsl explain <body>` traces every clause and condition with live values and
casts nothing. It is the first thing to reach for when a button does nothing.

`/mdsl safe` reverts to no-op for the session. The engine also flips itself into
safe mode automatically if the evaluator ever throws, so a bug degrades to
"does nothing" rather than a dead action bar.

Check `Logs/FrameXML.log` — line 1 should **not** say `FrameXML is modified or
corrupt`. If it does, the binary patch did not take.

---

## Iterating on the engine

The client will not load loose files for `Interface/FrameXML`, so every change
normally means rebuild the MPQ and restart.

`./tools/make-dev-addon.sh "<WoW>/Interface/AddOns"` builds an evaluation-only
addon for fast `/reload` iteration of the parser and conditions. It cannot cast,
by design. **Delete it before installing the real build.**

---

## Distributing to players

Players need the patched `Wow.exe` *and* the MPQ. That is a real cost — a
modified executable trips antivirus and is a much harder ask than dropping in a
file. Budget for it.

Players without the patch are not broken and not disadvantaged: they simply have
no `/mcast` command.

---

## Uninstalling

```bash
rm "<WoW>/Data/enUS/patch-enUS-4.MPQ"
mv "<WoW>/Wow.exe.orig" "<WoW>/Wow.exe"
```

Nothing else is touched. No Blizzard file is modified in place — the patched toc
and `ChatFrame.lua` exist only inside the patch archive, which the client stops
reading the moment it is removed.

---

## Why not an addon

Taint. Choosing a spell from game state and then casting it is exactly what the
protected-function system exists to prevent, and an addon cannot do it.

We hit this concretely. An early build registered `/mcast` in the global
`SlashCmdList`, which looked safe because it added rather than replaced. But
every addon writes into that table, so merely iterating it to find the command
taints the execution path:

```
AddOn ACP attempted to call a forbidden function CastSpellByName
from a tainted execution path
```

`SecureCmdList` is a file-local in `ChatFrame.lua` precisely so addons cannot
reach it — which is why registering there works, and why the only way in is to
edit that file. See `TECHNICAL_DETAILS.md`, "Why `/mcast` registers through
`SecureCmdList`".

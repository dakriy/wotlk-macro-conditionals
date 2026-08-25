# Technical details

This document explains how the pieces fit together at the FrameXML/Lua and
binary level, and why each non-obvious design decision was made the way it
was rather than the more obvious alternative.

The claims below were checked against a real WoW 3.3.5a client (build 12340,
enUS) — the FrameXML corpus extracted from the locale patch MPQs, `strings`
run against `Wow.exe`, and a secondary corpus of 82 installed addons — plus
live testing in game. **Status: working end to end.** Casting, conditions,
spell resolution and action-button tracking are all confirmed in a running
client.

---

## How a macro line reaches Lua, and why `/mcast` is a new command rather than an override

The client does not call a Lua "cast" function directly from a macro. The C
macro executor fires one `EXECUTE_CHAT_LINE` event per line into a hidden edit
box created for exactly this purpose:

```lua
-- ChatFrame.lua:2466
local editbox = CreateFrame("Editbox", "MacroEditBox");
editbox:RegisterEvent("EXECUTE_CHAT_LINE");
editbox:SetScript("OnEvent", function(self, event, line)
    ...
    self:SetText(line);
    ChatEdit_SendText(self);
end);
```

`ChatEdit_SendText` → `ChatEdit_ParseText` (both **global**, ChatFrame.lua:3659
and :3997). Action-bar macros and typed chat both funnel through here, which
is also where the real casting commands live:

```lua
-- ChatFrame.lua:964
local SecureCmdList = { };
...
-- ChatFrame.lua:1029
SecureCmdList["CAST"] = function(msg)
    local action, target = SecureCmdOptionParse(msg);
    ...
end
SecureCmdList["USE"] = SecureCmdList["CAST"];
```

An earlier design hooked `SlashCmdList["CAST"]`, on the assumption that the
built-in `/cast` handler lived in the same table every addon-registered slash
command uses. It does not — `SecureCmdList` is a separate, **file-local**
table, unreachable from another file, and `SlashCmdList["CAST"]` simply
doesn't exist. Two ways to reach real casting from injected code were
available:

- **Register a new command in `SlashCmdList` (chosen).** `SlashCmdList` is
  global (ChatFrame.lua:1431), and `ChatEdit_ParseText` iterates it for
  unrecognised commands (:4061), dispatching `value(msg, editBox)` and
  clearing the box. Registering `SLASH_MCAST1 = "/mcast"` here is purely
  additive — no Blizzard global is replaced, `/cast` macros are untouched,
  and the only cost is typing `/mcast` instead of `/cast`.
- **Replace `ChatEdit_ParseText`.** Would preserve `/cast` syntax, but means
  overriding a core global that every chat message in the game passes
  through — much higher blast radius for a UI text-parsing function that
  Blizzard may change between patches.

The additive route was taken. See the taint discussion below for why the
*command table* choice (not the message-routing choice) turned out to matter
more than expected.

## Why `/mcast` registers through `SecureCmdList`, not `SlashCmdList`, at runtime

The previous section describes how `/mcast` is *reached*. Once reached, it
still needs to call `CastSpellByName` — and that call is where the two tables
stop being interchangeable.

`SlashCmdList` is global specifically so addons can add commands to it, which
means any code that runs through it executes on a path addons have touched —
tainted, in the game's terminology. Calling a protected function like
`CastSpellByName` from a tainted path fails at runtime:

```
AddOn ACP attempted to call a forbidden function CastSpellByName
from a tainted execution path
```

`SecureCmdList` is `local` (ChatFrame.lua:964) for exactly the opposite
reason: Blizzard's own comment notes it's unreachable by addons *so that*
secure commands stay untainted. The property that first looked like an
obstacle — "we can't get to this table from outside the file" — is the same
property that makes casting from it work at all.

The fix is to inject the `/mcast` registration directly into `ChatFrame.lua`
during the FrameXML patch step (`tools/framexml_patch.py`), rather than
registering from an addon. That's only possible because the client's
signature check has already been defeated by the binary patch described
below — patched FrameXML content requires a patched client, full stop.

## Action button icons and cooldowns are driven by the action slot, not the macro body

`GetMacroSpell` exists in `Wow.exe` and looks like the natural way to tell an
action button what spell a macro will cast, but grepping the full FrameXML
corpus turns up zero references to it — it's simply unused by the stock UI.
Action buttons instead resolve icon, cooldown and usability from the C
action-slot API against the slot ID:

```lua
-- ActionButton.lua
local texture = GetActionTexture(action);              -- :169
local isUsable, notEnoughMana = IsUsableAction(self.action);  -- :317
local start, duration, enable = GetActionCooldown(self.action); -- :347
```

So replacing `GetMacroSpell` changes nothing, and matching Blizzard's own
approach means post-hooking `ActionButton_Update` /
`ActionButton_UpdateCooldown` and setting `self.icon` after the C-derived
value lands — both globals in `ActionButton.lua`, and both confirmed reachable
this way in game (the button previews the next ability to fire).

## `CastSpellByName`'s second argument is a unit token, not a boolean

Confirmed at both call sites in the corpus:

```lua
-- ChatFrame.lua:1036
CastSpellByName(action, target);
-- SecureTemplates.lua:339
CastSpellByName(spell, unit);
```

The DSL passes the resolved unit straight through rather than special-casing
`"player"` into a boolean, which is what makes `@lowest` and `@dispel`
targeting work as designed.

`CastSpellByID(spellID, unit)` also exists (SecureTemplates.lua:337) and is
used in preference to `CastSpellByName` whenever a clause resolves to a
numeric spell ID, since it skips the name round-trip entirely.

## The client signature-checks FrameXML, so a binary patch is required before any Lua patch

The original design assumed FrameXML could be replaced via a patch MPQ with
no binary changes — that binary patching was a separate, larger, skippable
tier. That assumption doesn't hold: the MPQ tier *requires* the binary tier.

Established by bisecting against a live client:

| Test | Archive | Result |
|---|---|---|
| 0 | none | loads fine, no message |
| 1 | custom MPQ, harmless non-FrameXML file | loads fine |
| 2 | custom MPQ, one stock FrameXML `.lua` replaced, **toc untouched** | `FrameXML is modified or corrupt`, then a fatal "Your game interface files are corrupt" on the loading screen |

The check covers file *contents*, not just `FrameXML.toc` — there's no
"replace a Lua file and leave the toc alone" loophole.
`Interface\FrameXML\FRAMEXML.TOC.SIG` is a 276-byte 2048-bit RSA signature
(`NGIS` magic) and can't be forged. The check itself lives at VA `0x8165e0`,
called from `0x52abd1`:

```asm
0052abd1  call 0x8165e0        ; validator -> status in eax
0052abd9  cmp eax, 3
0052abdc  ja  0x52ac12
0052abde  jmp [eax*4+0x52aeb4] ; 0..3; index 3 is success
```

Six byte edits force this comparison to return 3 unconditionally, which is
what makes the FrameXML/Lua changes here possible at all. `tools/wow_exe_patch.py`
holds them as a table of (original, replacement) byte strings; `install.py`
surveys every site before it writes anything and reports them under `--check`.

These are the same edits as Project Reforged's `patch-004`, deliberately: a
copy de-patched from a Reforged-patched `Wow.exe` and then run through
`install.py` comes back byte-identical. Shipping our own means the install
needs no Windows tool under wine, and that patching can be idempotent: an
already-patched client is a no-op, and a half-patched one is refused rather
than finished blindly. `patch-004`'s seventh line, `00 A1 26` → `00 16 4E`, is
neither applied nor checked: it touches a PE checksum rather than the
signature check, and at three bytes the replacement already occurs twice in a
pristine binary, so its presence proves nothing either way.

One earlier proposed fix — flipping the `ja` at file offset `0x129FDC` — was
discarded: both paths converge at `0x52ac12`, so it would only have
suppressed the log line while the client still refused to run.

Both tools report per site rather than in aggregate, so a partial patch is
visible as such — worth having, since Reforged's own patcher prints
`Error: Pattern not found` on every line even when it succeeds, and gives no
usable signal at all.

## A shadowed global, not a client quirk: guarding against the dev addon

Not a discovery about the client — a self-inflicted failure mode worth
documenting because of how convincingly it disguised itself. Addons load
*after* FrameXML. With the `MacroDSLDev` addon still installed alongside the
patched FrameXML copy, it re-executed every module and replaced the global
`MacroDSL` with an addon-context copy where `addonMode = true`.
`SecureCmdList["MCAST"]` resolves `MacroDSL` at call time, so it picked up
the shadow copy and returned without casting — while every other observable
insisted things were fine: `/mdsl` answered normally, and action-button icons
kept updating correctly, because the display hook had captured the
*original* table as an upvalue before the shadowing happened. Only casting
was silently dead.

The fix is `MACRODSL_SHADOWED`: the FrameXML copy marks itself
`fromFrameXML`, and every module refuses to load over it if an addon copy
tries, printing the addon folder to delete instead of failing silently.

## What the two patched files actually get, and how they are packaged

`tools/framexml_patch.py` makes exactly two edits, both additive:

- **`FrameXML.toc`** — the eight `MacroDSL_*.lua` lines appended at the end, so
  the engine loads last, after everything it hooks.
- **`ChatFrame.lua`** — a short block registering `/mcast` and `/mc` in
  `SecureCmdList`, inserted immediately after Blizzard's own `/cast`
  registration. Placement matters: it must land before the loop at
  ChatFrame.lua:1419 that hashes `SecureCmdList` into `hash_SecureCmdList`, or
  the command is never reachable.

Both edits detect line endings from the file itself, and the ChatFrame anchor
must match exactly once — so a build that differs fails loudly rather than
being quietly mis-patched.

The files never touch disk in between: `install.py` reads them out of the
client's archive, patches them in memory, and writes them into the new one.

`tools/mpq.py` packs that archive as MPQ **v2** with backslash internal paths,
matching Blizzard's own, and stores every file uncompressed — these are a few
hundred KB of Lua, and compression would only add a second thing that has to be
exactly right for the client to boot. Reading is the harder half: every file in
the 3.3.5a locale archives is zlib in 4 KB sectors with per-sector CRCs
(flags `0x84000200`, uniformly, across ~17,000 entries in `locale-enUS`,
`base-enUS` and the `patch-enUS` chain), so that is the one path implemented;
PKWARE implode, bzip2, LZMA and the audio codecs raise instead of being guessed
at. The reader was checked against 120 random files extracted with `smpq`,
including binary `.blp` textures — all byte-identical.

Patch archives load in ascending order (`patch-<locale>-2` through `-9`, then
`-A` through `-Z`) with later winning, and the loader stops at the first gap.
`install.py` therefore reads FrameXML from the highest archive that is not
ours, and writes to the slot immediately above it, rather than hardcoding `-4`.
FrameXML lives in the **locale** archives, not the base ones, which is why the
name is locale-qualified.

Loose files under `Interface/FrameXML` are not read at all; only
`Interface/AddOns` is loaded from disk. That is why every engine change
normally means rebuilding the archive and restarting the client, and why
`tools/make-dev-addon.sh` exists: it packages the parser and conditions as an
evaluation-only addon that can be reloaded with `/reload`. It cannot cast, by
design — see the shadowing section above for what happens if it is left
installed alongside a real build.

## Why `reserve` only models energy regen

`[reserve:…]` picks its pool from the power type of the clause's own spell
(`GetSpellInfo` index 6, via `DSL.SpellPowerType`), so it reads energy for a
feral druid and mana for a caster. It originally read energy unconditionally,
which was worse than simply not supporting other pools: `UnitPower` returns 0
for a pool the unit doesn't have, and the cost subtracted from it is the
clause spell's real cost whatever resource that is, so the guard immediately
below it failed every time. `[reserve:Corruption/Immolate]Shadow Bolt` wasn't
inert — it was a clause that could never fire, silently taking the rest of the
priority list with it.

Costs are only commensurable within one pool, so listed abilities whose power
type differs from the clause's are dropped from the plan rather than charged
against it. Before, a mixed list would subtract a 500-mana DoT from a 100-point
energy bar.

Regeneration is credited from `DSL.POWER_REGEN`, which deliberately contains
energy and nothing else. Energy is the only WotLK pool that refills off a clock
at a rate nothing modifies — flat 10/sec, not haste-scaled until Cataclysm.
Mana during a sustained rotation is bound by the five-second rule, so spirit
regen is off for precisely as long as you're casting and only MP5 and
Replenishment apply; rage and runic power are produced by combat events, not
elapsed time. None of those can be predicted from a timestamp, so the
simulation credits zero and degenerates to a budget sum.

The error direction is the thing to be deliberate about. Zero-regen is
*pessimistic*, whereas the energy model is mildly optimistic — and the
consequence of failing differs by pool. For energy, holding is the correct
rotational play, because the pool caps at 100 and waiting pays off. For mana,
holding is pure loss: there's no cap to overflow, so a too-conservative check
just means standing still at 60% mana. That asymmetry, not implementation
difficulty, is why the docs steer mana users toward a plain `[mana>20%]` floor
and treat `reserve` on mana as the narrower tool.

---

## Client API details this design depends on

| Detail | Where confirmed |
|---|---|
| FrameXML lives in the **locale** archives | extracted from `Data/enUS/patch-enUS-3.MPQ` |
| `patch-enUS-4.MPQ` is the right next slot | highest present is `patch-enUS-3.MPQ`; later wins |
| `FrameXML.toc` is a plain ordered list, appendable | 147 lines, with explicit `## add new modules above here` markers |
| `UnitAura` returns `name, rank, texture, count, debuffType, duration, expirationTime, caster` | BuffFrame.lua:125, TargetFrame.lua:352/413 — indices 4/7/8 all correct |
| `GetSpellInfo` cost at index 4 | addon corpus: `name, rank, icon, cost, funnel, power, ctime, min, max` |
| `notInterruptible` exists — index 9 casting, index 8 channel | addon corpus; both indices correct in `MacroDSL_Conditions.lua` |
| `SecureCmdOptionParse` is a C function and exists | used ~40× in ChatFrame.lua, never defined in Lua; present in `Wow.exe` strings |
| `GetComboPoints(unit, target)` | ComboFrame.lua:20 |
| `GetSpellName(id, bookType)` | SpellBookFrame.lua:362 |
| `GetActiveTalentGroup()` | StaticPopup.lua:39 |
| `UnitPower(unit, index)` | UnitFrame.lua:361 |
| `UnitThreatSituation(feedbackUnit, unit)` | UnitFrame.lua:432 |
| `GetTotemInfo(slot)` → `haveTotem, name, startTime, duration, icon` | TotemFrame.lua:34 |
| `GetWeaponEnchantInfo()` return order | BuffFrame.lua:400 |
| `SlashCmdList` is global; custom commands dispatch | ChatFrame.lua:1431, :4061 |
| Loose `Interface/FrameXML` is not loaded | only `Interface/AddOns` exists on disk |

## Behavior observed on a live client

| Behavior | Result |
|---|---|
| `UnitPower("player", 6)` reports runic power on a **0–100** scale, not scaled by 10 | read 0 when empty and 85 when high, so plain thresholds like `runicpower>=40` are correct as written |
| `UnitPower("player", 3)` stays live **in Dire Bear Form** | reads real energy and keeps climbing at the usual rate while shifted, and rage reads at the same time. `DSL.CanAfford("Shred")` flips false→true as it crosses the cost. This is the single assumption bear weaving rests on — see below |
| Spellbook walk via `GetSpellName(i, BOOKTYPE_SPELL)` populates | `Icy` resolved to Icy Touch against a live DK spellbook |
| Prefix ambiguity detection fires | yes |
| A spell's name is **not** its aura's name | Mangle (Cat) applies a debuff called plain `Mangle`. Found the hard way: `[nodebuff]Mangle (Cat)` fired every press and a `[reserve]` list naming it reserved its cost forever, which stalled the feral list at full energy. Aura lookups now retry on the name with its trailing parenthetical stripped |
| Condition evaluation and trace output | matches live values |
| Injected FrameXML is untainted and may cast | `/mcast Icy Touch` casts |
| `SecureCmdList` dispatch reaches typed chat **and** action-bar macros | yes |
| Action button icon + cooldown tracking via `ActionButton_Update` post-hook | button previews the next ability |
| Interface signature bypass (12-byte binary patch) | client starts, `FrameXML.log` clean |

### Energy in bear form

Worth isolating because every bear-weaving macro in `examples.md` is built on
it, and because it is not obvious: a druid in Dire Bear Form displays rage, and
a client that zeroed the pool it is not currently showing would have been a
reasonable implementation. It does not. Energy keeps ticking at its usual rate
while you are shifted, `UnitPower("player", 3)` reports it, and `UnitPower` for
rage answers in the same breath.

That is what makes the weave free: the energy you would have spent standing in
cat accrues anyway, so the bear globals cost nothing but the two shifts.

Checked in combat at low energy with a throwaway `/run` macro rather than by
reading the rotation's behaviour, so the reading is the client's, not this
engine's interpretation of it:

```
/run local e,r=UnitPower("player",3),UnitPower("player",1) DEFAULT_CHAT_FRAME:AddMessage("f="..(GetShapeshiftForm() or 0).." e="..e.." r="..r.." afford="..tostring(MacroDSL and MacroDSL.CanAfford("Shred")))
```

`GetShapeshiftForm()` returns 3 in Cat Form and 1 in Dire Bear Form, confirmed
at the same time.

Also surfaced along the way: the ambiguity message under-reported the match
count, because the scan stopped at the second hit. It now collects and names
every match.

## Open semantics

### `IsUsableSpell`'s second return

Present in `Wow.exe` strings, but used **nowhere** in FrameXML or in any of
the 82 installed addons in the corpus, so there's no way to tell from static
analysis alone whether its second return reports insufficient *energy* or
only mana.

Energy pooling doesn't depend on it either way: `DSL.CanAfford` compares
`DSL.EffectiveSpellCost` against `UnitPower`, both independently confirmed
above. `IsUsableSpell`'s *first* return is still consulted for form/target
state, where being wrong only costs a skipped clause rather than a wrong cast.

### Cost-nullifying procs

`GetSpellInfo` reports list price, not what a proc will let you pay, so cost
has to be adjusted by hand. `DSL.COST_PROCS` in `MacroDSL_Core.lua` maps class
to the auras that discount a cast, and `DSL.CostMultiplier` applies whichever
is up.

The table is keyed by **class**, not by aura name, because the name is not
enough to identify the proc: druids, mages and shamans all get a buff called
`Clearcasting`, and in WotLK the shaman one (Elemental Focus) is 40% off two
casts rather than a free one. Each entry also names the **power types** it
covers, because Omen of Clarity pays for offensive abilities only — applying
it to a druid's mana would let a bear-weaving macro believe it could afford a
shapeshift it cannot.

Procs that free a single named spell rather than the next cast of anything
(Surge of Light, Rime) are deliberately not modelled. They need a spell filter
as well as an aura, and a wrong guess produces a button that claims to be ready
and then does nothing.

### Taint behavior of injected FrameXML — resolved

Code loaded through `FrameXML.toc` **is** untainted and may call
`CastSpellByName`, but only when dispatched from a path addons cannot reach.
See the `SecureCmdList` section above.

## Known modeling simplifications

- `reserve` models energy regen as continuous 10/sec; it actually arrives as
  20 per 2-second tick, so the check is optimistic by up to most of one tick.
- `reserve` credits no regeneration at all on pools other than energy, so on
  mana it is pessimistic by whatever MP5 and Replenishment would have supplied
  over the plan. The error direction is deliberate — see "Why `reserve` only
  models energy regen" above — but it does mean a mana `reserve` holds sooner
  than a perfectly-informed one would.
- `DSL.GCD_MAX = 1.5` misreads any ability with a genuine ≤1.5s cooldown as
  ready.
- Single-action-per-frame relies on `GetTime()` being frame-constant.

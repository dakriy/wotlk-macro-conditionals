# Verification status

Checked against the real client at
`a local retail install` (build 3.3.5a, Interface
30300), by extracting the FrameXML corpus from the locale MPQs and reading it,
plus `strings` on `Wow.exe` and the 82 installed addons as a secondary corpus.

**Status: working end to end on a live client.** Casting, conditions, spell
resolution and action-button tracking all confirmed in game.

Getting there refuted **five** assumptions, four of them fatal. Every one was
found by testing, not reasoning — several looked settled right up until a probe
said otherwise. The sections below keep the evidence.

---

## Refuted — and fixed

### R1. The cast hook target does not exist

`MacroDSL_Exec.lua` hooks `SlashCmdList["CAST"]`. There is no such entry.
Casting commands live in a **different table**, and it is a file-local:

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

Being `local`, it cannot be reached from another file at all. `InstallHook`
would print "could not find SlashCmdList.CAST" and the engine would silently
never run.

**How macro lines actually reach Lua.** The C macro executor fires one
`EXECUTE_CHAT_LINE` event per line into a hidden edit box created for exactly
this purpose:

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
and :3997). Action-bar macros and typed chat both funnel through there.

Two viable fixes, both reaching untainted code inside the keypress call stack:

- **Additive (recommended).** `SlashCmdList` *is* global (ChatFrame.lua:1431,
  no `local`) and `ChatEdit_ParseText` iterates it for unrecognised commands
  (:4061), dispatching `value(msg, editBox)` and clearing the box for us. So
  register `SLASH_MCAST1 = "/mcast"`. Purely additive — no Blizzard global is
  replaced, and ordinary `/cast` macros are untouched. Costs `/mcast` instead
  of `/cast` in macro text.
- **Replace `ChatEdit_ParseText`.** Keeps `/cast` syntax, but overrides a core
  global that every chat message passes through. Higher blast radius.

### R2. `GetMacroSpell` is never called by FrameXML

Grepped the whole extracted corpus: **zero references**. `MacroDSL_Display.lua`
is inert.

Action buttons resolve icon, cooldown and usability from the C action-slot API
against the slot ID, not from the macro body:

```lua
-- ActionButton.lua
local texture = GetActionTexture(action);              -- :169
local isUsable, notEnoughMana = IsUsableAction(self.action);  -- :317
local start, duration, enable = GetActionCooldown(self.action); -- :347
```

`GetMacroSpell` does exist in `Wow.exe`, it is simply unused by the stock UI, so
replacing it changes nothing.

**Fix:** post-hook the global `ActionButton_Update` / `ActionButton_UpdateCooldown`
and set `self.icon` ourselves after the C-derived value lands. Confirmed
feasible — both are globals in ActionButton.lua — but it is genuine work, not
the ~20-line function I claimed earlier.

### R3. `CastSpellByName`'s second argument is a unit token

Not a boolean. Confirmed twice:

```lua
-- ChatFrame.lua:1036
CastSpellByName(action, target);
-- SecureTemplates.lua:339
CastSpellByName(spell, unit);
```

`DSL.Cast` special-cases `"player"` into `CastSpellByName(name, true)`, which is
wrong — pass the unit through. This also means `@lowest` and `@dispel` targeting
works as designed, which was the risk I flagged.

Bonus: `CastSpellByID(spellID, unit)` exists (SecureTemplates.lua:337) and is a
better cast primitive when the reference was numeric — no name round-trip.

### R4. The client signature-checks FrameXML contents, and refuses to run

**The single biggest error in the original design.** I claimed FrameXML could be
replaced via a patch MPQ with no binary changes, and that binary patching was a
separate, larger tier you could skip. False: the MPQ tier *requires* the binary
tier.

Established by bisect against the live client:

| Test | Archive | Result |
|---|---|---|
| 0 | none | loads fine, no message |
| 1 | custom MPQ, harmless non-FrameXML file | loads fine |
| 2 | custom MPQ, one stock FrameXML `.lua` replaced, **toc untouched** | `FrameXML is modified or corrupt`, then a fatal "Your game interface files are corrupt" on the loading screen |

So the check covers file *contents*, not just `FrameXML.toc`. There is no
"replace a Lua file and leave the toc alone" loophole. `Interface\FrameXML\FRAMEXML.TOC.SIG`
is a 276-byte 2048-bit RSA signature (`NGIS` magic) and cannot be forged.

The check lives at VA `0x8165e0`, called from `0x52abd1`:

```asm
0052abd1  call 0x8165e0        ; validator -> status in eax
0052abd9  cmp eax, 3
0052abdc  ja  0x52ac12
0052abde  jmp [eax*4+0x52aeb4] ; 0..3; index 3 is success
```

Fixed by the Project Reforged `patch-004` byte patches, which force the
comparison routine to return 3. See `INSTALL.md` §1b.

Note for the record: my first proposed fix — flipping the `ja` at file offset
`0x129FDC` — was wrong. Both paths converge at `0x52ac12`, so it would have
suppressed the log line while leaving the failure intact.

### R5. The "safely additive" command table was the tainted one

`SlashCmdList` was chosen for `/mcast` precisely because it is additive —
nothing of Blizzard's replaced, worst case being that our command does nothing.
That reasoning was backwards. It is a **global** (`ChatFrame.lua:1431`) that
every addon writes into, so `ChatEdit_ParseText` iterating it to find the
command taints the path before our handler is ever called:

```
AddOn ACP attempted to call a forbidden function CastSpellByName
from a tainted execution path
```

`SecureCmdList` is a file-local (`ChatFrame.lua:964`) *so that addons cannot
affect secure commands* — Blizzard's own comment says as much. Unreachable by
addons is the property that makes it work.

R1 had already recorded that `SecureCmdList` was unreachable, and treated that
as the reason to avoid it. Fixed by injecting the registration into
`ChatFrame.lua` (`tools/prepare-framexml.py`), which the R4 binary patch makes
possible.

### R6. The development addon silently shadows the engine

Not a client assumption — a self-inflicted one, recorded because it cost real
debugging time and produced a uniquely misleading failure.

Addons load *after* FrameXML. With `MacroDSLDev` still installed, it re-executed
every module and replaced the global `MacroDSL` with an addon-context copy where
`addonMode = true`. `SecureCmdList["MCAST"]` resolves `MacroDSL` at call time,
got the shadow, and returned without casting.

Every observable said "working": `/mdsl` answered, and action-button icons still
updated correctly — because the display hook had captured the *original* table
as an upvalue. Only casting was dead.

Fixed by `MACRODSL_SHADOWED`: the FrameXML copy marks itself `fromFrameXML`, and
every module bails if an addon copy tries to load over it, printing the folder
to delete.

---

## Confirmed

| # | Assumption | Evidence |
|---|---|---|
| C1 | FrameXML lives in the **locale** archives | extracted from `Data/enUS/patch-enUS-3.MPQ` |
| C2 | `patch-enUS-4.MPQ` is the right next slot | highest present is `patch-enUS-3.MPQ`; later wins |
| C3 | `FrameXML.toc` is a plain ordered list, appendable | 147 lines, with explicit `## add new modules above here` markers |
| C4 | `UnitAura` returns `name, rank, texture, count, debuffType, duration, expirationTime, caster` | BuffFrame.lua:125, TargetFrame.lua:352/413 — indices 4/7/8 all correct |
| C5 | `GetSpellInfo` cost at index 4 | addon corpus: `name, rank, icon, cost, funnel, power, ctime, min, max` |
| C6 | `notInterruptible` exists — index 9 casting, index 8 channel | addon corpus; both indices correct in `MacroDSL_Conditions.lua` |
| C7 | `SecureCmdOptionParse` is a C function and exists | used ~40× in ChatFrame.lua, never defined in Lua; present in `Wow.exe` strings |
| C8 | `GetComboPoints(unit, target)` | ComboFrame.lua:20 |
| C9 | `GetSpellName(id, bookType)` | SpellBookFrame.lua:362 |
| C10 | `GetActiveTalentGroup()` | StaticPopup.lua:39 |
| C11 | `UnitPower(unit, index)` | UnitFrame.lua:361 |
| C12 | `UnitThreatSituation(feedbackUnit, unit)` | UnitFrame.lua:432 |
| C13 | `GetTotemInfo(slot)` → `haveTotem, name, startTime, duration, icon` | TotemFrame.lua:34 |
| C14 | `GetWeaponEnchantInfo()` return order | BuffFrame.lua:400 |
| C15 | `SlashCmdList` is global; custom commands dispatch | ChatFrame.lua:1431, :4061 |
| C16 | Loose `Interface/FrameXML` is not loaded | only `Interface/AddOns` exists on disk |

---

## Confirmed in game

| Assumption | Result |
|---|---|
| `UnitPower("player", 6)` reports runic power on a **0–100** scale, not scaled by 10 | confirmed — read 0 when empty and 85 when high, so plain thresholds like `runicpower>=40` are correct as written |
| Spellbook walk via `GetSpellName(i, BOOKTYPE_SPELL)` populates | confirmed — `Icy` resolved to Icy Touch against a live DK spellbook |
| Prefix ambiguity detection fires | confirmed |
| Condition evaluation and trace output | confirmed against live values |
| Injected FrameXML is untainted and may cast | confirmed — `/mcast Icy Touch` casts |
| `SecureCmdList` dispatch reaches typed chat **and** action-bar macros | confirmed |
| Action button icon + cooldown tracking via `ActionButton_Update` post-hook | confirmed — button previews the next ability |
| Interface signature bypass (12-byte binary patch) | confirmed — client starts, `FrameXML.log` clean |

Also surfaced: the ambiguity message under-reported the match count, because
the scan stopped at the second hit. It now collects and names every match.

---

## Still unverified

### U1. `IsUsableSpell` semantics

Present in `Wow.exe` strings, but used **nowhere** in FrameXML or in any of the
82 installed addons, so the corpus cannot tell us whether its second return
reports insufficient *energy* or only mana.

Pooling depended entirely on this. **Fixed by no longer depending on it:**
`DSL.CanAfford` compares `DSL.SpellCost` (C5) against `UnitPower` (C11), both
verified. `IsUsableSpell`'s *first* return is still consulted for form/target
state, where being wrong only costs a skipped clause.

### ~~U2. Taint behaviour of injected FrameXML~~ — RESOLVED

Confirmed in game: code loaded through `FrameXML.toc` **is** untainted and may
call `CastSpellByName`, but only when dispatched from a path addons cannot
reach. See R5.

---

## Modelling caveats (unchanged)

- `reserve` models energy regen as continuous 10/sec; it actually arrives as 20
  per 2-second tick, so the check is optimistic by up to most of one tick.
- `DSL.GCD_MAX = 1.5` misreads any ability with a genuine ≤1.5s cooldown as
  ready.
- Single-action-per-frame relies on `GetTime()` being frame-constant.

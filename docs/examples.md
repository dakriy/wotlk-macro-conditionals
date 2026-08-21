# Examples

Condition reference is in [language.md](language.md). This file is macros.

- [Feral cat, single target](#feral-cat-single-target)
- [Feral AoE](#feral-aoe)
- [Bear weaving](#bear-weaving)
- [Simpler patterns](#simpler-patterns)
- [Predicate targeting](#predicate-targeting)
- [Debugging](#debugging)

---

## Feral cat, single target

The reference case — Wowhead's full WotLK priority list, energy pooling and all,
in 200 of the 255 characters available.

```
/mcast [energy<40]Tiger;[cd:Tiger>15]Berserk;[cp>0,nobuff]Savage Roar;[buff:Clearcasting]Shred;[cp=5,nodebuff]Rip;[nodebuff]Rake;[nodebuff]Mangle (Cat);[reserve:Savage Roar/Rip/Rake/Mangle (Cat)]Shred
```

| Priority | Clause |
|---|---|
| Energy < 40, Tiger's Fury ready | `[energy<40]Tiger` |
| Berserk ready, TF on cooldown ≥ 15s | `[cd:Tiger>15]Berserk` |
| ≥1 combo point, Savage Roar expired | `[cp>0,nobuff]Savage Roar` |
| Clearcasting proc | `[buff:Clearcasting]Shred` |
| 5 combo points, Rip expired | `[cp=5,nodebuff]Rip` |
| Rake expired | `[nodebuff]Rake` |
| Mangle expired | `[nodebuff]Mangle (Cat)` |
| Energy to spare | `[reserve:…]Shred` |
| Otherwise pool | *nothing to write — pooling is the default* |

Two things are doing more work than they look. `[reserve:…]` is the whole
"do I have energy to spare, counting what I'll need for refreshes" rule, and the
final "otherwise pool" needs no clause at all: when `reserve` fails, nothing
matches and nothing is cast.

`Savage` and `Mangle` are ambiguous prefixes and must be written in full — see
[Naming spells](language.md#naming-spells), because the failure is silent.

### Shred needs you behind the target

The client can't tell where you are relative to a mob, so `Shred` gets issued
and refused server-side when you're in front. Keep a second button that swaps
the filler:

```
/mcast [energy<40]Tiger;[cd:Tiger>15]Berserk;[cp>0,nobuff]Savage Roar;[cp=5,nodebuff]Rip;[nodebuff]Rake;Mangle (Cat)
```

Or fold both into one with `[mod:alt]`, which is a stock condition.

---

## Feral AoE

On a real pack, Swipe beats maintaining bleeds on everything.

```
/mcast [energy<40]Tiger;[cd:Tiger>15]Berserk;[cp>0,nobuff]Savage Roar;[cp=0,nodebuff]Rake;Swipe (Cat)
```

Rake is gated on `cp=0`, not on the bleed being down, because it's only there to
buy a combo point — Swipe generates none, so without it Savage Roar could never
come back up, and Savage Roar is +30% to every Swipe after it.

The bare `Swipe (Cat)` at the end already means *wait for 50 energy, then
Swipe*. Pooling is the default.

---

## Bear weaving

When you're energy starved, Dire Bear Form has rage-funded abilities to spend
the time on, and **energy keeps regenerating while you're in bear** — so the
weave costs no cat casts at all, as long as you shift back before capping. Worth
roughly 4% DPS.

> Wowhead and Icy Veins now call bear weaving obsolete. That's an **April 2023
> hotfix to WotLK Classic** which made Omen of Clarity proc from Faerie Fire.
> 3.3.5a has no such hotfix, so on a private server it's fully live.

Energy regenerating in bear is the premise, and it's confirmed on this client —
see [Energy in bear form](TECHNICAL_DETAILS.md#energy-in-bear-form).

### Use two macros, not one

Don't write this as one macro with `form:` guards on every clause. It doesn't
fit, and it doesn't need to.

**Druid forms swap the action bar.** A macro in slot *N* of the Cat page and a
macro in slot *N* of the Bear page are the same key — two macros, one button,
255 characters each instead of 255 shared.

The macro still does the shifting: the cat list ends by casting Dire Bear Form,
the bear list exits by casting Cat Form. The bar swap just routes your *next*
press to the right list.

```
press in cat  ->  cat list   ->  casts Dire Bear Form  ->  bar swaps
press again   ->  bear list  ->  ... casts Cat Form    ->  bar swaps back
```

Each shift costs a press and a global cooldown either way. The one requirement
is that the swap actually happens — stock behaviour, but Bartender and Dominos
can be told not to.

### Single target

**Cat page**, 252 characters:

```
/mc [energy<40]Tiger;[cd:Tiger>15]Berserk;[cp>0,nobuff]Savage Roar;[buff:Clearcasting]Shred;[cp=5,nodebuff]Rip;[nodebuff]Rake;[nodebuff:Mangle]Mangle (Cat);[reserve:Savage Roar/Rip/Rake/48566]Shred;[energy<40,debuff:Rip>4s,nobuff:Berserk]Dire Bear Form
```

**Bear page**, 133 characters:

```
/mc [energy>70][debuff:Rip<3s][buff:Clearcasting]Cat Form;[nopool]Enrage;[nopool]Mangle (Bear);[nopool]Lacerate;[nopool]Maul;Cat Form
```

The cat list is the single-target rotation with one clause added at the bottom:
weaving replaces the *pool* step and nothing else, so the entry sits below the
`reserve` filler. When `reserve` fails you have no cat cast worth making, and
that's exactly the moment to shift.

The bear list exits on energy > 70, Rip about to drop, or a Clearcasting proc
worth spending in cat — three OR'd groups on one clause.

Two details you need if you edit these:

- **`[nopool]` on every rage clause.** An unaffordable clause pools, stopping
  the list. At 10 rage, Mangle (Bear) would match, fail its cost check and halt
  before the exit — stranding you in bear on a dead button. `[nopool]` makes it
  fall through, and the bare `Cat Form` at the end guarantees a way out.
- **`[nodebuff:Mangle]Mangle (Cat)`** — the condition and the spell differ on
  purpose. The condition is an aura prefix matching either form's Mangle, so one
  clause is satisfied by the bear Mangle your weave is already applying. Drop it
  entirely if your raid has an Arms warrior; Trauma is the same debuff.

The `48566` in the reserve list is the one spell ID left in this file. Spelled
out it lands at 259 — over the limit by four.

### AoE

Same shape, with the bear globals going to Swipe (Bear). Maul is worth queuing:
with Glyph of Maul it doubles its own damage *and* its chance to proc Omen of
Clarity, which sends you back to cat sooner.

**Cat page**, 160 characters:

```
/mc [energy<40]Tiger;[cd:Tiger>15]Berserk;[cp>0,nobuff]Savage Roar;[cp=0,nodebuff]Rake;[reserve:Savage Roar]Swipe (Cat);[energy<40,nobuff:Berserk]Dire Bear Form
```

**Bear page**, 100 characters:

```
/mc [energy>70][buff:Clearcasting]Cat Form;[nopool]Enrage;[nopool]Swipe (Bear);[nopool]Maul;Cat Form
```

Note the Swipe filler is `[reserve:Savage Roar]Swipe (Cat)` here, not the bare
`Swipe (Cat)` of the non-weaving version. A bare clause would pool at low energy
and stop the list before it ever reached the entry — the weave would never fire.

### Lacerate weaving

The advanced variant, worth a further ~2% on fights over ~100 seconds. Lacerate
ticks are ~18% of your bear damage, bypass armor and can crit, and re-stacking
from zero is expensive — so this list spends Clearcasting procs on Lacerate and
will even risk capping energy rather than let the stack drop.

**Bear page**, 232 characters. Cat page unchanged.

```
/mc [debuff:Lacerate<3s,nopool]Lacerate;[energy>70][debuff:Rip<3s]Cat Form;[debuff:Lacerate<5,nopool]Lacerate;[debuff:Lacerate<9s,nopool]Lacerate;[buff:Clearcasting]Cat Form;[nopool]Enrage;[nopool]Mangle (Bear);[nopool]Maul;Cat Form
```

`[debuff:Lacerate<5]` counts stacks; `[debuff:Lacerate<9s]` counts seconds. The
emergency refresh sits above the exit and the stack-building below it: a
Lacerate about to drop outranks going back to cat, building a stack doesn't.

Not implemented: the guide's "under 10 rage, powershift for the Furor rage". It
needs a trip through caster form for a global. Enrage answers the same problem.

---

## Simpler patterns

**Execute range**

```
/mcast [hp<20]Execute;Mortal Strike
```

**Refresh a DoT before it drops**

```
/mcast [debuff:Corruption<3s]Corruption;[debuff:Unstable Affliction<3s]Unstable Affliction;Shadow Bolt
```

**Spend a proc**

```
/mcast [buff:Hot Streak]Pyroblast;[buff:Fingers]Ice Lance;Frostbolt
```

**One macro for both specs** — stock 3.3.5a has no spec conditional

```
/mcast [spec:1]Mangle (Cat);[spec:2]Starfire
```

**Interrupt only when it will land**

```
/mcast [interruptible]Kick
```

**Emergency self-heal above rotation**

```
/mcast [myhp<35,ready:Healthstone]Healthstone;[myhp<50]Regrowth;Wrath
```

**Shaman totem and imbue upkeep**

```
/mcast [noimbue:mainhand]Windfury Weapon;[totem:Searing<5]Searing Totem;Lightning Bolt
```

**Death knight rune spending**

```
/mcast [runes:frost>=1,runes:unholy>=1]Obliterate;[runicpower>=60]Frost Strike;Blood Strike
```

---

## Predicate targeting

Choosing a unit from game state and then casting on it — the one thing an addon
fundamentally cannot do.

**Heal whoever needs it most**

```
/mcast [@lowest,hp<50]Nourish;[@lowest]Rejuvenation
```

**Dispel without picking a target first**

```
/mcast [@dispel:magic]Remove Curse
```

**Party-only triage while in a raid**

```
/mcast [@lowest:party]Flash Heal
```

---

## Debugging

When a button does nothing, ask why:

```
/mdsl explain                    the macro on your cursor
/mdsl explain MyRotation         a macro by name
/mdsl explain /mcast [energy<40]TF;Shred
```

It prints each clause, each condition with pass/fail, and the decision —
including whether it deliberately pooled.

```
/mdsl check Savage      is this name what I think it is
/mdsl debug             log every cast decision as it happens
/mdsl safe              revert to stock casting for the session
```

`/mdsl debug` is the one that catches ambiguous *aura* prefixes, which fail
quietly otherwise.

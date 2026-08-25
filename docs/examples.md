# Examples

Condition reference is in [language.md](language.md). This file is macros.

- [Feral cat, single target](#feral-cat-single-target)
- [Feral burst, short fights](#feral-burst-short-fights)
- [Feral AoE](#feral-aoe)
- [Bear weaving](#bear-weaving)
- [Simpler patterns](#simpler-patterns)
- [Predicate targeting](#predicate-targeting)
- [Debugging](#debugging)

---

## Feral cat, single target

Wowhead's full WotLK priority list, energy pooling and all, in 200 of the 255
characters available.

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

`[reserve:…]` carries the "do I have energy to spare, counting refreshes" rule.
The final "otherwise pool" needs no clause: when `reserve` fails, nothing matches
and nothing is cast.

`Savage` and `Mangle` are ambiguous prefixes, so both are written in full. The
failure is silent — see [Naming spells](language.md#naming-spells).

### Shred needs you behind the target

The client can't tell where you're standing, so `Shred` gets issued and refused
server-side when you're in front. Keep a second button that swaps the filler:

```
/mcast [energy<40]Tiger;[cd:Tiger>15]Berserk;[cp>0,nobuff]Savage Roar;[cp=5,nodebuff]Rip;[nodebuff]Rake;Mangle (Cat)
```

Or fold both into one with `[mod:alt]`, which is a stock condition.

---

## Feral burst, short fights

The single-target list above assumes the fight lasts long enough for Rip to tick
out. On trash, in PvP, and on anything that dies inside half a minute it doesn't:
you spend globals building to five combo points for a bleed the target never
survives. These two swap the finisher priority to Ferocious Bite and gate every
ability on how much target is actually left.

Two versions, same shape. Take the Mangle one unless you can rely on standing
behind the target.

### Without Shred

219 characters. Nothing here needs you positioned.

```
/mcast [energy<40]Tiger;[cp>0,cp<3,nobuff,hp>50]Savage Roar;[cp=5,debuff<3s,hp>60]Rip;[cp>=3,hp<20][cp=5,hp<35][cp=5,buff:Clearcast,energy>=30][cp=5,energy>=65]Ferocious Bite;[cp<5,nodebuff,hp>25]Rake;[cp<5]Mangle (Cat)
```

| Priority | Clause | Why |
|---|---|---|
| Energy < 40, Tiger's Fury ready | `[energy<40]Tiger` | Free 60 energy and +80 AP; the only cooldown in the list |
| 1–2 cp, Savage Roar down, target above 50% | `[cp>0,cp<3,nobuff,hp>50]Savage Roar` | +30% physical. `cp<3` stops it eating a finisher's points; `hp>50` keeps it off things that won't live to benefit |
| 5 cp, target above 60%, Rip down or expiring | `[cp=5,debuff<3s,hp>60]Rip` | "Is there enough target left for a 16s bleed?" |
| Under 20%, 3+ cp | `[cp>=3,hp<20]` | Dump the Bite rather than build toward a finisher the mob won't see |
| Under 35%, 5 cp | `[cp=5,hp<35]` | Fire at base cost — no pooling on something dying |
| 5 cp, Clearcasting, 30+ energy | `[cp=5,buff:Clearcast,energy>=30]` | A proc waives the 35 base cost but the extra-energy conversion still runs, so full value costs 30, not 65 |
| 5 cp, 65+ energy | `[cp=5,energy>=65]` | 35 cost plus 30 converted into extra damage |
| Rake missing, target above 25% | `[cp<5,nodebuff,hp>25]Rake` | A 9s bleed isn't worth applying to something already dying |
| Filler | `[cp<5]Mangle (Cat)` | Both the combo builder and the +30% bleed debuff. Bare, so it pools to 45 |
| Otherwise pool | *nothing to write* | Every builder is gated `cp<5`, so at 5 cp with nothing affordable the list holds energy |

### With Shred

248 characters, and the usual caveat — [Shred needs you behind the
target](#shred-needs-you-behind-the-target).

```
/mc [energy<40]Tiger;[cp>0,cp<3,nobuff,hp>50]Savage Roar;[cp<5,buff:Clearc]Shred;[cp=5,debuff<3s,hp>60]Rip;[cp>2,hp<20][cp=5,hp<35][cp=5,buff:Clearc,energy>29][cp=5,energy>64]Ferocio;[cp<5,nodebuff,hp>25]Rake;[cp<5,nodebuff]Mangle (Cat);[cp<5]Shred
```

Same list with two changes. Shred takes over as filler, so **Mangle drops to
debuff upkeep** — `[cp<5,nodebuff]` instead of a bare clause, since its job is
now the +30% to Rake and Rip rather than combo generation. And a Clearcasting
proc gets its own clause above Rip: Shred is 60 energy, the biggest save in the
kit, and `cp<5` stops the proc buying a combo point you can't hold.

| Priority | Clause | Why |
|---|---|---|
| Energy < 40, Tiger's Fury ready | `[energy<40]Tiger` | |
| 1–2 cp, Savage Roar down, target above 50% | `[cp>0,cp<3,nobuff,hp>50]Savage Roar` | |
| Clearcasting, below 5 cp | `[cp<5,buff:Clearc]Shred` | Spend the proc on the most expensive ability you own |
| 5 cp, target above 60%, Rip down or expiring | `[cp=5,debuff<3s,hp>60]Rip` | |
| Under 20%, 3+ cp | `[cp>2,hp<20]` | |
| Under 35%, 5 cp | `[cp=5,hp<35]` | |
| 5 cp, Clearcasting, 30+ energy | `[cp=5,buff:Clearc,energy>29]` | |
| 5 cp, 65+ energy | `[cp=5,energy>64]` | |
| Rake missing, target above 25% | `[cp<5,nodebuff,hp>25]Rake` | |
| Mangle debuff missing | `[cp<5,nodebuff]Mangle (Cat)` | Upkeep only, not a filler |
| Filler | `[cp<5]Shred` | Bare, so it pools to 60 |

### Why the thresholds are what they are

**`hp` is a percentage**, so every health gate here reads very differently on a
boss than on trash. That is the point — these lists are for targets where 35%
means "about to die". On a raid boss, use the [single-target
list](#feral-cat-single-target) instead.

**Ferocious Bite converts up to 30 extra energy into damage**, which is why the
normal case waits for 65 rather than firing at its 35 cost. The Clearcasting
clause exists because that conversion is a separate step from paying the cost: a
free Bite still drains the 30 and still gets the damage, so a proc drops the
full-value threshold from 65 to 30. Verified against AzerothCore's
`SpellEffects.cpp`, where the drain runs in the effect handler while `TakePower`
returns early on a zero cost.

**No Faerie Fire.** It costs a global and returns about 1.8% physical damage
against boss armor, so it needs roughly 57 globals — call it a minute of fight —
before it repays the global it cost. Against lower-armor trash the gain shrinks
faster than the cost does: ~86 globals at 6000 armor. On the fights these lists
are for it is a loss, and in a group someone else's Faerie Fire covers you
anyway.

**No Berserk.** A three-minute cooldown lands on whichever pull happens to come
up rather than the one that needs it. Keep it on its own key.

### The short names, and two that bite

`Ferocio` and `Clearc` in the Shred version are golf, forced by the character
ceiling; the Mangle version has room to spell them out. Both resolve identically.

Two shorter prefixes look reasonable and resolve to **nothing**, silently:

| Prefix | Resolves to | Collides with |
|---|---|---|
| `Shr` | nothing | Shredding Attacks, the passive that cuts Shred's cost |
| `Feroci` | nothing | Ferocity, the tier-1 feral passive |
| `Ferocio` | Ferocious Bite | diverges from Ferocity at the 7th character |
| `Savage R` | Savage Roar | excludes Savage Defense |

`Mangle (Cat)` cannot be shortened at all here. It carries a bare `nodebuff`
test, and the [base-name fallback](language.md#auras) that lets it see the plain
`Mangle` debuff needs balanced parentheses — `Mangle (C` resolves fine as a
spell but kills the aura lookup. Check anything you shorten with `/mdsl check`.

---

## Feral AoE

On a real pack, Swipe beats maintaining bleeds on everything.

```
/mcast [energy<40]Tiger;[cd:Tiger>15]Berserk;[cp>0,nobuff]Savage Roar;[cp=0,nodebuff]Rake;Swipe (Cat)
```

Rake is gated on `cp=0`, not on the bleed being down. It's only there to buy a
combo point: Swipe generates none, so without it Savage Roar could never come
back up — and Savage Roar is +30% to every Swipe after it.

The bare `Swipe (Cat)` already means *wait for 50 energy, then Swipe*. Pooling is
the default.

---

## Bear weaving

When you're energy starved, Dire Bear Form has rage-funded abilities to spend the
time on, and **energy keeps regenerating while you're in bear**. Shift back
before capping and the weave costs no cat casts at all. Worth roughly 4% DPS.

> Wowhead and Icy Veins now call bear weaving obsolete. That's an **April 2023
> hotfix to WotLK Classic** which made Omen of Clarity proc from Faerie Fire.
> 3.3.5a has no such hotfix, so on a private server it's fully live.

That premise is confirmed on this client — see
[Energy in bear form](TECHNICAL_DETAILS.md#energy-in-bear-form).

### Use two macros, not one

Don't write this as one macro with `form:` guards on every clause. It doesn't
fit, and it doesn't need to.

**Druid forms swap the action bar.** Slot *N* of the Cat page and slot *N* of the
Bear page are the same key. Two macros, one button, 255 characters each.

The macro still does the shifting — the cat list ends by casting Dire Bear Form,
the bear list exits by casting Cat Form. The bar swap only routes your *next*
press to the right list.

```
press in cat  ->  cat list   ->  casts Dire Bear Form  ->  bar swaps
press again   ->  bear list  ->  ... casts Cat Form    ->  bar swaps back
```

Each shift costs a press and a global cooldown either way.

The swap has to actually happen. It's stock behaviour, but Bartender and Dominos
can be configured out of it.

### Single target

**Cat page**, 252 characters:

```
/mc [energy<40]Tiger;[cd:Tiger>15]Berserk;[cp>0,nobuff]Savage Roar;[buff:Clearcasting]Shred;[cp=5,nodebuff]Rip;[nodebuff]Rake;[nodebuff]Mangle (Cat);[reserve:Savage Roar/Rip/Rake/Mangle (Cat)]Shred;[energy<40,debuff:Rip>4s,nobuff:Berserk]Dire Bear Form
```

**Bear page**, 133 characters:

```
/mc [energy>70][debuff:Rip<3s][buff:Clearcasting]Cat Form;[nopool]Enrage;[nopool]Mangle (Bear);[nopool]Lacerate;[nopool]Maul;Cat Form
```

The cat list is the single-target rotation with one clause added at the bottom.
Weaving replaces the *pool* step and nothing else, so the entry sits below the
`reserve` filler: when `reserve` fails you have no cat cast worth making, which
is exactly when to shift.

The bear list exits on energy > 70, Rip about to drop, or a Clearcasting proc
worth spending in cat — three OR'd groups on one clause.

Two things to know before you edit these:

- **`[nopool]` on every rage clause.** An unaffordable clause pools and stops the
  list. At 10 rage Mangle (Bear) matches, fails its cost check and halts before
  the exit, stranding you in bear on a dead button. `[nopool]` makes it fall
  through; the bare `Cat Form` guarantees a way out.
- **The Mangle clause is satisfied from either form.** The debuff both Mangles
  apply is called plain `Mangle`, and aura lookups
  [fall back to the base name](language.md#auras), so the bear Mangle your weave
  already applies keeps the cat clause quiet. Drop the clause entirely if your
  raid has an Arms warrior — Trauma is the same debuff, though you'll want
  `[noanydebuff]` to see theirs, since `nodebuff` means *yours*.

### AoE

Same shape, with the bear globals going to Swipe (Bear). Maul is worth queuing:
Glyph of Maul doubles its damage *and* its chance to proc Omen of Clarity, which
sends you back to cat sooner.

**Cat page**, 160 characters:

```
/mc [energy<40]Tiger;[cd:Tiger>15]Berserk;[cp>0,nobuff]Savage Roar;[cp=0,nodebuff]Rake;[reserve:Savage Roar]Swipe (Cat);[energy<40,nobuff:Berserk]Dire Bear Form
```

**Bear page**, 100 characters:

```
/mc [energy>70][buff:Clearcasting]Cat Form;[nopool]Enrage;[nopool]Swipe (Bear);[nopool]Maul;Cat Form
```

The Swipe filler is `[reserve:Savage Roar]Swipe (Cat)` here, not the bare
`Swipe (Cat)` of the non-weaving version. A bare clause would pool at low energy
and stop the list before reaching the entry, so the weave would never fire.

### Lacerate weaving

The advanced variant, worth a further ~2% on fights over ~100 seconds. Lacerate
ticks are ~18% of your bear damage, bypass armor and can crit, and re-stacking
from zero is expensive. So this list spends Clearcasting procs on Lacerate and
will risk capping energy rather than let the stack drop.

**Bear page**, 232 characters. Cat page unchanged.

```
/mc [debuff:Lacerate<3s,nopool]Lacerate;[energy>70][debuff:Rip<3s]Cat Form;[debuff:Lacerate<5,nopool]Lacerate;[debuff:Lacerate<9s,nopool]Lacerate;[buff:Clearcasting]Cat Form;[nopool]Enrage;[nopool]Mangle (Bear);[nopool]Maul;Cat Form
```

`[debuff:Lacerate<5]` counts stacks; `[debuff:Lacerate<9s]` counts seconds. The
emergency refresh sits above the exit, stack-building below it: a Lacerate about
to drop outranks going back to cat, building a stack doesn't.

Not implemented: the guide's "under 10 rage, powershift for the Furor rage". It
needs a trip through caster form for a global, and Enrage solves the same
problem.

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

Choosing a unit from game state and then casting on it. The one thing an addon
cannot do.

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

It prints every clause and condition with pass/fail, and the decision — including
whether it pooled on purpose.

```
/mdsl check Savage      is this name what I think it is
/mdsl debug             log every cast decision as it happens
/mdsl safe              revert to stock casting for the session
```

`/mdsl debug` is the one that catches ambiguous *aura* prefixes. They fail
quietly otherwise.

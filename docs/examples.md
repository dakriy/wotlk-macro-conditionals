# Examples

## Feral cat, full WotLK priority list

The reference case. Every one of these rules is expressible.

| Priority | Written as |
|---|---|
| Energy < 40 and Tiger's Fury ready → Tiger's Fury | `[energy<40]Tiger` |
| Berserk ready and TF on cooldown ≥ 15s → Berserk | `[cd:Tiger>15]Berserk` |
| ≥1 combo point and Savage Roar expired → Savage Roar | `[cp>0,nobuff]Savage Roar` |
| Clearcasting proc → spend it on Shred | `[buff:Clearcasting]Shred` |
| 5 combo points and Rip expired → Rip | `[cp=5,nodebuff]Rip` |
| Rake expired → Rake | `[nodebuff]Rake` |
| Mangle (Cat) expired → Mangle (Cat) | `[nodebuff]Mangle (Cat)` |
| Energy to spare → Shred | `[reserve:Savage Roar/Rip/Rake/Mangle (Cat)]Shred` |
| Otherwise pool | falls out automatically |

```
/mcast [energy<40]Tiger;[cd:Tiger>15]Berserk;[cp>0,nobuff]Savage Roar;[buff:Clearcasting]Shred;[cp=5,nodebuff]Rip;[nodebuff]Rake;[nodebuff]Mangle (Cat);[reserve:Savage Roar/Rip/Rake/Mangle (Cat)]Shred
```

200 characters.

Notes on why this works:

- **Spells are spelled out, because there is room.** Reach for a prefix or an
  ID only when you need the characters back. `Tiger` stays a prefix because it
  is unique and short; the rest are written in full.
- **Two of those names cannot be shortened to a prefix.** `Mangle` matches Cat
  and Bear. **`Savage` matches Savage Roar and Savage Defense**, the passive
  every druid learns at level 40. An ambiguous reference does not error — the
  clause is skipped in silence, which on this macro would mean never roaring at
  all. `/mdsl check Savage` reports it rather than guessing. Check a prefix
  before you trust it; a full name is never ambiguous.
- `Clearcasting` is matched against the auras actually on you, not the
  spellbook; procs have no spellbook entry, so this is not a spell reference
  at all.
- The `ready:` checks on Tiger's Fury and Berserk are gone — clauses skip
  themselves on cooldown.
- "Pooling energy first if needed" needs no syntax. Any clause that matches but
  cannot be afforded stops evaluation, so the button does nothing until energy
  arrives.
- The final "otherwise pool" is not written either: when `reserve` fails, no
  clause matches and nothing is cast.

### Shred needs you behind the target

The client cannot determine your position relative to an arbitrary unit, so
`Shred` will be issued and refused server-side when you are in front. Keep a
second button that swaps the filler:

```
/mcast [energy<40]Tiger;[cd:Tiger>15]Berserk;[cp>0,nobuff]Savage Roar;[cp=5,nodebuff]Rip;[nodebuff]Rake;Mangle (Cat)
```

Or fold it into one with a modifier, since `mod:` is a stock condition:

```
/mcast [mod:alt,buff:Clearcasting]Mangle (Cat);[buff:Clearcasting]Shred;...
```

---

## Feral AoE

Wowhead's AoE priority is much shorter than the single-target one, because on a
real pack Swipe out-damages maintaining bleeds on every target:

| Priority | Written as |
|---|---|
| Energy < 40 and Tiger's Fury ready → Tiger's Fury | `[energy<40]Tiger` |
| Berserk ready and TF on cooldown ≥ 15s → Berserk | `[cd:Tiger>15]Berserk` |
| ≥1 combo point and Savage Roar expired → Savage Roar | `[cp>0,nobuff]Savage Roar` |
| No combo points, pack will outlive 5 Swipes → Rake | `[cp=0,nodebuff]Rake` |
| Otherwise Swipe (Cat), pooling first | `Swipe (Cat)` |

```
/mcast [energy<40]Tiger;[cd:Tiger>15]Berserk;[cp>0,nobuff]Savage Roar;[cp=0,nodebuff]Rake;Swipe (Cat)
```

101 characters.

Rake is here only to buy a combo point for Savage Roar — that is why it is
gated on `cp=0` rather than on the bleed being down. Swipe generates no combo
points, so without that clause Savage Roar could never come back up, and Savage
Roar is a 30% buff to every Swipe that follows.

The last clause is bare on purpose. "Pooling Energy first if needed" is the
default behaviour, so a naked `Swipe (Cat)` already means *wait for 50 energy,
then Swipe*. There is no `reserve` here because nothing else is competing for the
energy.

The one judgement call the macro cannot make is "will this pack outlive five
Swipes" — you decide that by choosing this button over the single-target one.

---

## Bear weaving

Bear weaving fills the dead air in the cat rotation. When you are energy
starved, Dire Bear Form has rage-funded abilities to spend the time on, and
**energy keeps regenerating while you are in bear**, so the weave costs no cat
casts at all as long as you shift back before capping.

That last part is the whole premise, and it is confirmed on this client rather
than assumed — energy ticks up at its usual rate while shifted, and the
`energy` condition reads it correctly there. See *Energy in bear form* in
[TECHNICAL_DETAILS.md](TECHNICAL_DETAILS.md) for the check.

> Wowhead and Icy Veins both now describe bear weaving as obsolete. That is
> because of an **April 2023 hotfix to WotLK Classic** that made Omen of
> Clarity proc from Faerie Fire (Feral). AzerothCore is original 3.3.5a and
> carries no such hotfix, so on a private server the technique is fully live
> and is worth roughly 4% DPS.

### Put it on two bars, not one

The obvious way to write this is one macro holding both branches, each clause
guarded by `form:`. Do not. It does not fit — the full weave plus a full cat
rotation is over 400 characters spelled out — and it does not need to.

**Druid forms swap the action bar.** Cat Form and Dire Bear Form each replace
the main bar with their own page, so a macro in slot *N* of the Cat page and a
macro in slot *N* of the Bear page are **the same key**. Two macros, one
button, and 255 characters each instead of 255 shared.

The shapeshift itself is still cast by the macro — the cat list ends by casting
Dire Bear Form, the bear list starts by casting Cat Form. The bar swap does
none of the work; it only routes your *next* press to the right list once the
form has already changed:

```
press in cat  ->  cat list  ->  casts Dire Bear Form  ->  bar swaps
press again   ->  bear list ->  ... -> casts Cat Form  ->  bar swaps back
```

Each shift costs one press and one global cooldown, which is true of any way
you write this.

The one requirement is that the swap actually happens. It is stock 3.3.5a
behaviour, but a bar addon (Bartender, Dominos) can be configured to suppress
it, and then one page's list runs in the wrong form.

### Single target

**Cat page** — 252 characters:

```
/mc [energy<40]Tiger;[cd:Tiger>15]Berserk;[cp>0,nobuff]Savage Roar;[buff:Clearcasting]Shred;[cp=5,nodebuff]Rip;[nodebuff]Rake;[nodebuff:Mangle]Mangle (Cat);[reserve:Savage Roar/Rip/Rake/48566]Shred;[energy<40,debuff:Rip>4s,nobuff:Berserk]Dire Bear Form
```

**Bear page** — 133 characters:

```
/mc [energy>70][debuff:Rip<3s][buff:Clearcasting]Cat Form;[nopool]Enrage;[nopool]Mangle (Bear);[nopool]Lacerate;[nopool]Maul;Cat Form
```

| Priority | Written as |
|---|---|
| **Cat page** | |
| Energy < 40 and Tiger's Fury ready → Tiger's Fury | `[energy<40]Tiger` |
| Berserk ready, TF on cooldown ≥ 15s → Berserk | `[cd:Tiger>15]Berserk` |
| ≥1 combo point, Savage Roar expired → Savage Roar | `[cp>0,nobuff]Savage Roar` |
| Clearcasting proc → Shred | `[buff:Clearcasting]Shred` |
| 5 combo points, Rip expired → Rip | `[cp=5,nodebuff]Rip` |
| Rake expired → Rake | `[nodebuff]Rake` |
| Mangle debuff gone → Mangle (Cat) | `[nodebuff:Mangle]Mangle (Cat)` |
| Energy to spare → Shred | `[reserve:Savage Roar/Rip/Rake/48566]Shred` |
| Energy < 40, Rip has room, no Berserk → weave | `[energy<40,debuff:Rip>4s,nobuff:Berserk]Dire Bear Form` |
| **Bear page** | |
| Energy > 70, or Rip < 3s, or Clearcasting → Cat Form | `[energy>70][debuff:Rip<3s][buff:Clearcasting]Cat Form` |
| → Enrage | `[nopool]Enrage` |
| → Mangle (Bear) | `[nopool]Mangle (Bear)` |
| → Lacerate | `[nopool]Lacerate` |
| → Maul | `[nopool]Maul` |
| Nothing left to spend → Cat Form | `Cat Form` |

The entry clause is last on the cat page because bear weaving replaces the
*pool* step at the bottom of that list and nothing else. When `reserve` fails
you have no cat cast worth making, and that is exactly the moment to shift.

The cat page is the one macro here that still carries a spell ID: `48566` in
the `reserve` list, where the full `Mangle (Cat)` would put it at 259 and over
the limit. That is the only reason — this ID is buying characters, not settling
an ambiguity, and the same spell is written out on the clause above it. Every
other macro in this file fits spelled out.

The three exit conditions are one clause with three OR'd groups, which is how
Blizzard's grammar already reads multiple bracket sets.

### Why the clauses look like this

Two engine behaviours shape them, and both are worth knowing before you edit:

- **A clause skips itself when its spell is unusable in your current form.**
  This is why the split needs no `form:` guards at all. It also means a stray
  cat clause on the bear page is inert rather than harmful.
- **Affordability is checked before usability**, so an unaffordable clause
  *pools* — the macro casts nothing and stops rather than trying the next
  clause. In bear that would strand you: at 10 rage, Mangle (Bear) would match,
  fail its cost check and halt the list before the exit. Hence `[nopool]` on
  every rage-funded clause, which makes them fall through, and the bare
  `Cat Form` at the end to guarantee a way out.

### AoE

Same shape. The bear globals go to Swipe (Bear) rather than Mangle and
Lacerate, and Maul is worth queuing — with Glyph of Maul it both doubles Maul's
damage and doubles its chance to proc Omen of Clarity, which sends you back to
cat sooner.

**Cat page** — 160 characters:

```
/mc [energy<40]Tiger;[cd:Tiger>15]Berserk;[cp>0,nobuff]Savage Roar;[cp=0,nodebuff]Rake;[reserve:Savage Roar]Swipe (Cat);[energy<40,nobuff:Berserk]Dire Bear Form
```

**Bear page** — 100 characters:

```
/mc [energy>70][buff:Clearcasting]Cat Form;[nopool]Enrage;[nopool]Swipe (Bear);[nopool]Maul;Cat Form
```

Note the Swipe filler is `[reserve:Savage Roar]Swipe (Cat)` here, not the bare
`Swipe (Cat)` of the non-weaving AoE macro. A bare clause would pool when energy ran low and
stop the list before it ever reached the entry clause — the weave would never
fire. `reserve` fails its condition instead of pooling, so evaluation
continues.

### Lacerate weaving

The room the split frees up is enough for the advanced variant too. Wowhead
puts this at a further ~2% on fights longer than about 100 seconds: Lacerate
ticks are roughly 18% of your bear damage, they bypass armor and can crit with
Primal Gore, and re-stacking from zero is expensive enough to be worth
protecting. So this list will spend Clearcasting procs on Lacerate and will
even risk capping energy rather than let the stack drop.

**Bear page** — 232 characters, replacing the single-target bear macro above:

```
/mc [debuff:Lacerate<3s,nopool]Lacerate;[energy>70][debuff:Rip<3s]Cat Form;[debuff:Lacerate<5,nopool]Lacerate;[debuff:Lacerate<9s,nopool]Lacerate;[buff:Clearcasting]Cat Form;[nopool]Enrage;[nopool]Mangle (Bear);[nopool]Maul;Cat Form
```

The cat page is unchanged.

Note `[debuff:Lacerate<5]` and `[debuff:Lacerate<9s]` are the same condition
with different value suffixes: a bare number compares **stacks**, an `s`
suffix compares **remaining seconds**. That is what lets "build to 5 stacks"
and "refresh before it falls off" sit in one priority list. The emergency
refresh is above the exit clause and the stack-building rules are below it,
which is exactly the guide's ordering — a Lacerate about to drop outranks
going back to cat, but building a stack does not.

### Deliberately absent

The guide's "if under 10 rage, powershift inside Dire Bear Form for the Furor
rage". That needs a shift out to caster form and back, which leaves you briefly
in cloth for a global. Enrage is the better answer to the same problem and is
already in the list.

### On Mangle upkeep

The cat page keeps its own Mangle clause even though the weave applies Mangle
(Bear) constantly, because the two are not interchangeable the moment you stop
weaving. Note the condition and the spell are deliberately different: it is
written `[nodebuff:Mangle]Mangle (Cat)`, not `[nodebuff]Mangle (Cat)`. The
condition is an *aura* prefix, matched against the debuffs actually on the
target, and since Mangle (Cat) and Mangle (Bear) never coexist that prefix is
unambiguous there. One clause is therefore satisfied by either form's Mangle,
and an active weave keeps it up for free.

This is the exact opposite of the spellbook rule — `Mangle` is a bad spell
reference and a good aura reference. If your raid has an Arms warrior you can
drop the clause entirely; Trauma is the same debuff.

### Clearcasting and pooling

`[buff:Clearcast]Shred` fires no matter how little energy you have. That is
worth stating because it did not always: `GetSpellInfo` reports a spell's list
price, so the clause used to match, fail the cost check at anything under 42
energy, and pool — wasting the proc in the one situation where pooling is
strictly wrong. Affordability now accounts for the procs that are up, so a free
cast reads as free.

The discount is scoped to what Omen of Clarity actually pays for, which is
offensive abilities. Your shapeshift mana is not covered, so the entry clause
in the weave macros cannot talk itself into a shift it cannot afford.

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

The capability an addon cannot have.

**Heal whoever needs it most, one keypress**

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
/mdsl explain
/mdsl explain MyRotation
/mdsl explain /mcast [energy<40]TF;Shred
```

It prints each clause, each condition with pass/fail, and the decision —
including whether it deliberately pooled.

Name resolution problems are their own class of bug:

```
/mdsl check Mangle      -> ambiguous (matches 2 spells)
/mdsl check 48566       -> Mangle (Cat)
/mdsl check Tiger       -> Tiger's Fury
```

`/mdsl debug` logs every cast decision as it happens — including ambiguous aura
prefixes, which fail quietly otherwise. `/mdsl safe` reverts to stock casting
for the session.

# Examples

## Feral cat, full WotLK priority list

The reference case. Every one of these rules is expressible.

| Priority | Written as |
|---|---|
| Energy < 40 and Tiger's Fury ready → Tiger's Fury | `[energy<40]Tiger` |
| Berserk ready and TF on cooldown ≥ 15s → Berserk | `[cd:Tiger>15]Berserk` |
| ≥1 combo point and Savage Roar expired → Savage Roar | `[cp>0,nobuff]52610` |
| Clearcasting proc → spend it on Shred | `[buff:Clearcast]Shred` |
| 5 combo points and Rip expired → Rip | `[cp=5,nodebuff]Rip` |
| Rake expired → Rake | `[nodebuff]Rake` |
| Mangle (Cat) expired → Mangle (Cat) | `[nodebuff]48566` |
| Energy to spare → Shred | `[reserve:52610/Rip/Rake/48566]Shred` |
| Otherwise pool | falls out automatically |

```
/mcast [energy<40]Tiger;[cd:Tiger>15]Berserk;[cp>0,nobuff]52610;[buff:Clearcast]Shred;[cp=5,nodebuff]Rip;[nodebuff]Rake;[nodebuff]48566;[reserve:52610/Rip/Rake/48566]Shred
```

171 characters.

Notes on why this works:

- `Tiger` and `Berserk` are unique prefixes in a druid's spellbook. Two names
  here are not, and both are written as spell IDs. `Mangle` matches Cat and
  Bear. **`Savage` matches Savage Roar and Savage Defense**, the passive every
  druid learns at level 40 — so Savage Roar is `52610`. `/mdsl check Savage`
  reports the ambiguity rather than guessing, and an ambiguous reference makes
  the clause skip silently, which on this macro means never roaring at all.
  Check a prefix before you trust it.
- `Clearcast` is matched against the auras actually on you, not the spellbook;
  procs have no spellbook entry.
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
/mcast [energy<40]Tiger;[cd:Tiger>15]Berserk;[cp>0,nobuff]52610;[cp=5,nodebuff]Rip;[nodebuff]Rake;48566
```

Or fold it into one with a modifier, since `mod:` is a stock condition:

```
/mcast [mod:alt,buff:Clearcast]48566;[buff:Clearcast]Shred;...
```

---

## Feral AoE

Wowhead's AoE priority is much shorter than the single-target one, because on a
real pack Swipe out-damages maintaining bleeds on every target:

| Priority | Written as |
|---|---|
| Energy < 40 and Tiger's Fury ready → Tiger's Fury | `[energy<40]Tiger` |
| Berserk ready and TF on cooldown ≥ 15s → Berserk | `[cd:Tiger>15]Berserk` |
| ≥1 combo point and Savage Roar expired → Savage Roar | `[cp>0,nobuff]52610` |
| No combo points, pack will outlive 5 Swipes → Rake | `[cp=0,nodebuff]Rake` |
| Otherwise Swipe (Cat), pooling first | `62078` |

```
/mcast [energy<40]Tiger;[cd:Tiger>15]Berserk;[cp>0,nobuff]52610;[cp=0,nodebuff]Rake;62078
```

89 characters.

Rake is here only to buy a combo point for Savage Roar — that is why it is
gated on `cp=0` rather than on the bleed being down. Swipe generates no combo
points, so without that clause Savage Roar could never come back up, and Savage
Roar is a 30% buff to every Swipe that follows.

The last clause is bare on purpose. "Pooling Energy first if needed" is the
default behaviour, so a naked `62078` already means *wait for 50 energy, then
Swipe*. There is no `reserve` here because nothing else is competing for the
energy.

The one judgement call the macro cannot make is "will this pack outlive five
Swipes" — you decide that by choosing this button over the single-target one.

---

## Bear weaving

Bear weaving fills the dead air in the cat rotation. When you are energy
starved, Dire Bear Form has rage-funded abilities to spend the time on, and
**energy keeps regenerating while you are in bear**, so the weave costs no cat
casts at all as long as you shift back before capping.

> Wowhead and Icy Veins both now describe bear weaving as obsolete. That is
> because of an **April 2023 hotfix to WotLK Classic** that made Omen of
> Clarity proc from Faerie Fire (Feral). AzerothCore is original 3.3.5a and
> carries no such hotfix, so on a private server the technique is fully live
> and is worth roughly 4% DPS.

### Single target

| Priority | Written as |
|---|---|
| In bear, energy > 70 → back to Cat Form | `[form:1,energy>70]768` |
| In bear → Mangle (Bear) | `[nopool]48564` |
| In bear → Lacerate | `[nopool]48568` |
| In bear, nothing left to spend → Cat Form | `[form:1]768` |
| *(the cat priority list, unchanged)* | |
| Energy < 40, Rip has room, no Berserk → Dire Bear Form | `[energy<40,debuff:Rip>4s,nobuff:Berserk]9634` |

```
/mc [form:1,energy>70]768;[nopool]48564;[nopool]48568;[form:1]768;[energy<40]Tiger;[cd:Tiger>15]50334;[cp>0,nobuff]52610;[buff:Clear]Shred;[cp=5,nodebuff]Rip;[nodebuff]Rake;[reserve:52610/Rip/Rake]Shred;[energy<40,debuff:Rip>4s,nobuff:Berserk]9634
```

247 characters — eight to spare, and that tightness is the whole story of this
macro. See *What had to be cut* below.

The entry clause is last because bear weaving replaces the *pool* step at the
bottom of the cat list, and nothing else. When `reserve` fails you have no cat
cast worth making, and that is exactly the moment to shift.

### Why the clauses are ordered this way

Two engine behaviours dictate the shape, and getting either backwards breaks
the macro:

- **A clause skips itself when its spell is unusable in your current form.**
  So Mangle (Bear) and Lacerate need no `form:` guard — they are inert in cat.
  Cat Form and Dire Bear Form *do* need guards, because they are castable in
  the form you are already in and would shift you back out.
- **Affordability is checked before usability.** A cat clause reached while you
  are in bear form sees "conditions pass, cannot afford" and *pools*, stopping
  the macro dead — you would stand in bear pressing a button that does nothing.
  That is why the bear branch comes first, why its clauses carry `[nopool]`,
  and why it ends with an unconditional `[form:1]768`. Together those make the
  branch exhaustive: in bear form the macro can never fall through into the cat
  clauses.

### AoE

Same idea, but the two bear globals go to Swipe (Bear) rather than Mangle and
Lacerate, and Maul is worth queuing — with Glyph of Maul it both doubles Maul's
damage and doubles its chance to proc Omen of Clarity, which sends you back to
cat sooner:

```
/mc [form:1,energy>70]768;[nopool]48562;[nopool]48480;[form:1]768;[energy<40]Tiger;[cd:Tiger>15]50334;[cp>0,nobuff]52610;[cp=0,nodebuff]Rake;[reserve:52610]62078;[energy<40,nobuff:Berserk]9634
```

192 characters.

Note the Swipe filler is `[reserve:52610]62078` here, not the bare `62078` of
the non-weaving AoE macro. A bare clause would pool when energy ran low and
stop the macro before it ever reached the entry clause — the weave would never
fire. `reserve` fails instead of pooling, so evaluation continues.

### What had to be cut

Wowhead's full bear weave does not fit in 255 characters alongside a complete
cat rotation. Cut, in the order you should add them back if you free up room:

| Cut | Costs | Why it went |
|---|---|---|
| Exit on `debuff:Rip<3s` and on Clearcasting | 40 | The entry guard `debuff:Rip>4s` covers most of it, since a 40→70 energy weave is only about three seconds |
| `[nopool]5229` — Enrage | 13 | 20 rage instantly and +15% bear damage with King of the Jungle. One minute cooldown, so it improves one weave a minute |
| `[nopool]48480` — Maul | 14 | The on-swing filler once Mangle is on cooldown |
| Cat-form Mangle upkeep | 23 | Mangle (Bear) applies the same 30% bleed debuff, so an active weave keeps it up for free. **If you stop weaving, Mangle can drop.** An Arms warrior's Trauma also covers it |

If you want the cat Mangle clause back, write it as
`[nodebuff:Mangle]48566` rather than `[nodebuff]48566`. That is an *aura*
prefix, matched against the debuffs actually on the target, and since Mangle
(Cat) and Mangle (Bear) never coexist the prefix is unambiguous there — so one
clause is satisfied by either form's Mangle. This is the opposite of the
spellbook rule: `Mangle` is a bad spell reference and a good aura reference.

Also deliberately absent: the guide's "if under 10 rage, powershift inside Dire
Bear Form for the Furor rage". That would need a shift out to caster form and
back, which is two more clauses and leaves you briefly in cloth. Enrage is the
better answer to the same problem.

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

# Examples

## Feral cat, full WotLK priority list

The reference case. Every one of these rules is expressible.

| Priority | Written as |
|---|---|
| Energy < 40 and Tiger's Fury ready → Tiger's Fury | `[energy<40]Tiger` |
| Berserk ready and TF on cooldown ≥ 15s → Berserk | `[cd:Tiger>15]Berserk` |
| ≥1 combo point and Savage Roar expired → Savage Roar | `[cp>0,nobuff]Savage` |
| Clearcasting proc → spend it on Shred | `[buff:Clearcast]Shred` |
| 5 combo points and Rip expired → Rip | `[cp=5,nodebuff]Rip` |
| Rake expired → Rake | `[nodebuff]Rake` |
| Mangle (Cat) expired → Mangle (Cat) | `[nodebuff]48566` |
| Energy to spare → Shred | `[reserve:Savage/Rip/Rake/48566]Shred` |
| Otherwise pool | falls out automatically |

```
#showtooltip
/mcast [energy<40]Tiger;[cd:Tiger>15]Berserk;[cp>0,nobuff]Savage;[buff:Clearcast]Shred;[cp=5,nodebuff]Rip;[nodebuff]Rake;[nodebuff]48566;[reserve:Savage/Rip/Rake/48566]Shred
```

173 characters.

Notes on why this works:

- `Tiger`, `Savage` and `Berserk` are unique prefixes in a druid's spellbook.
  `Mangle` is not — it matches both Cat and Bear forms — so Mangle (Cat) is
  written as its spell ID, `48566`. `/mdsl check Mangle` reports the ambiguity
  rather than guessing.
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
#showtooltip
/mcast [energy<40]Tiger;[cd:Tiger>15]Berserk;[cp>0,nobuff]Savage;[cp=5,nodebuff]Rip;[nodebuff]Rake;48566
```

Or fold it into one with a modifier, since `mod:` is a stock condition:

```
/mcast [mod:alt,buff:Clearcast]48566;[buff:Clearcast]Shred;...
```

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

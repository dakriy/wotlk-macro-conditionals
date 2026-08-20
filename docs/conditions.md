# Condition reference

Conditions not listed here are handed to Blizzard's own parser, so every stock
condition (`mod:`, `stance:`, `form:`, `harm`, `help`, `combat`, `stealth`,
`equipped:`, `group:`, `pet:`, `actionbar:`, `button:`, `flyable`, `indoors`,
`channeling:`, …) keeps working unchanged.

Notation: *unit* means the group's unit, set by `@unit`, defaulting to `target`.

---

## Resources

Always the player. Absolute by default; add `%` to the value for a percentage.

| Condition | Example |
|---|---|
| `energy` | `[energy<40]` |
| `mana` | `[mana<20%]` |
| `rage` | `[rage>=20]` |
| `focus` | `[focus>50]` |
| `runicpower` | `[runicpower>=60]` |
| `happiness` | `[happiness<2]` |
| `power` | current power type, whatever it is |
| `cp` | combo points on *unit* |

## Health

| Condition | Meaning |
|---|---|
| `hp` | percentage, on *unit*. `[hp<20]Execute` |
| `myhp` | percentage, always the player |
| `health` | absolute, on *unit* |
| `pethp` | percentage, pet |

`hp:player<40` also works — the argument overrides the unit.

## Cooldowns

The global cooldown does **not** count as a cooldown. Anything at or under
1.5s is treated as ready (`DSL.GCD_MAX`), otherwise every clause would fail for
a second and a half after each cast.

| Condition | Meaning |
|---|---|
| `ready[:spell]` | off cooldown. Defaults to the clause's spell |
| `cd[:spell]` | seconds remaining. `[cd:Tiger's Fury>15]` |
| `itemcd:item` | seconds remaining on an item |

You rarely need `ready` — clauses skip themselves on cooldown already.

## Auras

No operator = presence. A number compares stacks. An `s` suffix compares
remaining seconds. Absent auras read as zero of both. In every row `[:name]` is
optional and defaults to the clause's spell.

| Condition | Unit | Caster |
|---|---|---|
| `buff[:name]` | player | anyone |
| `mybuff[:name]` | player | you |
| `debuff[:name]` | *unit* | **you** |
| `anydebuff[:name]` | *unit* | anyone |
| `unitbuff[:name]` | *unit* | anyone |

```
[buff:Clearcasting]Shred
[debuff:Rip<3s]Rip
[noanydebuff:Mangle (Cat)]Mangle (Cat)     any feral's Mangle counts
[unitbuff:Power Word: Shield]              on your target
```

So `[cp=5,nodebuff]Rip` means `[cp=5,nodebuff:Rip]Rip` — your Rip missing from
*unit*, not from you.

Aura names do not have to be spells you know — `Clearcasting`, `Fingers of
Frost` and `Hot Streak` are procs with no spellbook entry. They are matched
against the auras actually on the unit, exact name first and then unique
prefix, so `[buff:Clearcast]` is enough. Spell IDs work here too. An ambiguous
prefix matches nothing; `/mdsl debug` reports it.

## Casting

| Condition | Meaning |
|---|---|
| `casting[:name]` | *unit* is casting or channelling |
| `interruptible` | *unit* is casting something interruptible |

`interruptible` depends on the `notInterruptible` return from
`UnitCastingInfo`, which is believed to exist in 3.3.5a but is unverified. If it
is absent this degrades to "is casting". See `TECHNICAL_DETAILS.md`.

## Situational

| Condition | Meaning |
|---|---|
| `threat` | 0–3 from `UnitThreatSituation` against *unit* |
| `range[:spell]` | spell is in range of *unit* |
| `usable[:spell]` | `IsUsableSpell` first return (form/target state, not power) |
| `known[:spell]` | resolves to a known spell |
| `spec` | active talent group. `[spec:1]` — stock has no such condition |
| `moving` | player is moving |
| `boss` | *unit* is a boss or level-skull |
| `level` | *unit*'s level |
| `item:name` | count in bags |
| `totem[:name]` | seconds of totem remaining, 0 when absent |
| `imbue[:mainhand\|offhand]` | weapon enchant; seconds with an operator |
| `runes:type` | ready runes of `blood`/`unholy`/`frost`/`death`; death runes count for every type |

```
[spec:1]Mangle (Cat);[spec:2]Starfire
[totem:Searing<5]Searing Totem
[noimbue:mainhand]Windfury Weapon
[runes:frost>=1,runes:unholy>=1]Obliterate
```

## reserve

```
[reserve:Savage Roar/Rip/Rake/Mangle (Cat)]Shred
```

True when you can cast this clause's spell now **and** still afford to reapply
every listed ability as it expires, counting regeneration in the meantime.

This is the "do I have resources to spare" test that separates a filler from
pooling. The simulation walks the expiries in ascending order, accruing regen
and paying each cost as it comes due, capped at the pool's maximum.

Each listed spell is paired with the aura of the **same name**, checked as a
player buff first and then as your debuff on *unit*. That holds for the WotLK
feral abilities and most DoTs. Where it does not, the ability reads as "due
now", which errs toward pooling — conservative, not wrong.

Costs come from `GetSpellInfo`, so talents and glyphs are accounted for
automatically. A cost-nullifying proc that is up right now — Clearcasting and
its kin — is credited against **this clause's own cast**, but not against the
listed abilities: the proc is spent here and will not still be up when they
come due.

### Which pool it reads

Whichever one **this clause's own spell** spends — energy for `Shred`, mana for
`Wrath`. Listed abilities that spend a different resource are skipped rather
than charged against the pool, so mixing them is harmless but pointless:
`[reserve:Moonfire/Rake]Shred` budgets for Rake only.

Only energy accrues over the simulated plan, at a flat 10/sec (energy regen was
not haste-scaled until Cataclysm). Every other pool credits **no** regeneration,
which reduces the check to a plain budget sum: *can I pay for all of this out of
what I have right now?* Mana is left out because the five-second rule means
spirit regen is off for exactly as long as you are casting, leaving only MP5 and
Replenishment; rage and runic power come from combat events rather than a clock.
Crediting nothing makes those pools read pessimistically rather than wrongly.

That pessimism matters when you choose where to use this. For energy, failing
`reserve` means pooling, which is the correct play — energy caps at 100, so
waiting has a real payoff. For mana it just means standing still, and mana has
no cap to waste. A plain floor is usually the better mana idiom:

```
[mana>20%]Wrath
```

Reach for `[reserve:…]` on mana only when you specifically want "don't cast
filler if it would cost me a DoT refresh."

## lua

```
[lua:UnitPower("player", 3) > 40 and not IsMounted()]
```

Compiled once and cached, evaluated in a restricted environment with read-only
access to globals. Errors are swallowed and treated as false — turn on
`/mdsl debug` to see them.

Avoid `]` inside the expression; it ends the condition group early.

---

## Clause modifiers

Not conditions — they configure the clause and always pass.

| Flag | Effect |
|---|---|
| `force` | do not skip this clause when its spell is on cooldown |
| `nopool` | fall through instead of pooling when unaffordable |

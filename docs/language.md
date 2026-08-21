# The language

The grammar is Blizzard's, unchanged. If you can write a stock macro you can
write these — there are just more conditions available.

```
/mcast [cond,cond][cond] Spell; [cond] Other Spell; Fallback
```

- `;` separates **clauses**. The first clause whose conditions pass wins.
- Conditions in one `[...]` group are **AND**'d; multiple groups are **OR**'d.
- A clause with no brackets always passes — use it as the fallback.

`/mcast` (short form `/mc`) is a new command, not a replacement. Your existing
`/cast` macros are untouched.

Anything this doesn't recognise is handed to Blizzard's parser, so `mod:`,
`stance:`, `form:`, `harm`, `combat`, `equipped:`, `stealth`, `group:` and the
rest keep working exactly as they always did.

## Writing a condition

```
name
name:argument
name operator value
noname                     negation
```

Operators are `>` `<` `>=` `<=` `=` `~=`. A value is a plain number, a
percentage (`20%`), or seconds (`4s`).

## Three defaults worth knowing

These are why the macros in [examples.md](examples.md) are as short as they are.

**A bare condition refers to the clause's own spell.**

```
[nodebuff]Rip     means   [nodebuff:Rip]Rip
```

**A clause skips itself when its spell is on cooldown.** You never need
`[ready:X]`. `[force]` opts out.

**Unit-relative conditions follow the group's unit**, default `target`. `@unit`
sets it; conditions prefixed `my` always mean you.

## Pooling

When a clause's conditions pass but you can't afford the spell, the engine casts
**nothing** and stops — it does not fall through to something cheaper.

That is how "pool energy first" is expressed. A feral short on energy for Rake
should wait for Rake, not spend it on Shred. Keep pressing; the press where
energy crosses the line fires it. `[nopool]` opts out.

Affordability accounts for cost-nullifying procs, so a Clearcasting Shred is
affordable at 0 energy.

---

# Conditions

*unit* below means the group's unit, set by `@unit`, defaulting to `target`.

## Resources

Always the player. Absolute by default; add `%` for a percentage.

| | |
|---|---|
| `energy` `mana` `rage` `focus` `runicpower` `happiness` | `[energy<40]`, `[mana<20%]` |
| `power` | whatever the current power type is |
| `cp` | combo points on *unit* |
| `runes:type` | ready runes of `blood`/`unholy`/`frost`/`death`; death runes count for every type |

## Health

| | |
|---|---|
| `hp` | percentage, on *unit* — `[hp<20]Execute` |
| `myhp` | percentage, always you |
| `health` | absolute, on *unit* |
| `pethp` | percentage, pet |

`hp:player<40` also works — the argument overrides the unit.

## Cooldowns

| | |
|---|---|
| `cd[:spell]` | seconds remaining — `[cd:Tiger's Fury>15]` |
| `ready[:spell]` | off cooldown |
| `itemcd:item` | seconds remaining on an item |

The global cooldown does not count; anything at or under 1.5s reads as ready.
You rarely need `ready` — clauses already skip themselves on cooldown.

## Auras

No operator is a presence test, a number compares **stacks**, an `s` suffix
compares **remaining seconds**. An absent aura reads as zero of both, which is
why `<3s` is the natural "refresh it" test — it covers expiring *and* already
gone.

| | Unit | Caster |
|---|---|---|
| `buff[:name]` | player | anyone |
| `mybuff[:name]` | player | you |
| `debuff[:name]` | *unit* | **you** |
| `anydebuff[:name]` | *unit* | anyone |
| `unitbuff[:name]` | *unit* | anyone |

```
[buff:Clearcasting]Shred
[debuff:Rip<3s]Rip
[buff:Lock and Load>=2]Explosive Shot
[noanydebuff:Mangle (Cat)]Mangle (Cat)     any feral's Mangle counts
```

`debuff` means *your* debuff, because a rotation almost always means its own
DoT and another druid's Rip must not read as yours. Use `anydebuff` when any
caster will do.

Aura names are matched against the auras actually present, not the spellbook —
exact first, then unique prefix — so `[buff:Clearcast]` finds Clearcasting even
though procs have no spellbook entry. IDs work too.

## Casting

| | |
|---|---|
| `casting[:name]` | *unit* is casting or channelling |
| `interruptible` | *unit* is casting something interruptible |

`interruptible` rests on `UnitCastingInfo`'s `notInterruptible` return, which is
unverified on 3.3.5a. If it turns out to be absent this degrades to "is
casting".

## Situational

| | |
|---|---|
| `threat` | 0–3 from `UnitThreatSituation` against *unit* |
| `range[:spell]` | spell is in range of *unit* |
| `usable[:spell]` | form and target state, not power |
| `known[:spell]` | resolves to a known spell |
| `spec` | active talent group — `[spec:1]`, which stock has no equivalent for |
| `moving` | player is moving |
| `boss` | *unit* is a boss or level-skull |
| `level` | *unit*'s level |
| `item:name` | count in bags |
| `totem[:name]` | seconds remaining, 0 when absent |
| `imbue[:mainhand\|offhand]` | weapon enchant; seconds with an operator |

## reserve

```
[reserve:Savage Roar/Rip/Rake/Mangle (Cat)]Shred
```

True when you can cast this clause's spell now **and** still afford to reapply
everything listed as it expires, counting regeneration in the meantime. This is
the test that separates a filler from pooling.

Each listed spell is paired with the aura of the same name, checked as your buff
then as your debuff on *unit*. Costs come from the client, so talents and glyphs
are handled; a proc that is up is credited against this clause's own cast but
not against the listed abilities, since it will be spent here.

The pool is whichever one **this clause's spell** spends — energy for `Shred`,
mana for `Wrath` — and abilities spending anything else are ignored rather than
charged. Only energy accrues over the plan, at 10/sec. Everything else credits
no regeneration, which makes the check a plain budget sum and errs toward
pooling.

That is why `reserve` suits energy and rarely suits mana: failing it means
waiting, which pays off against a 100 energy cap but just means standing still
for a pool with no cap. `[mana>20%]Wrath` is usually the better mana idiom.

## Clause modifiers

Not conditions — they configure the clause and always pass. They can sit in any
group and apply to the whole clause, so they still take effect when the group
they're written in evaluates false.

| | |
|---|---|
| `force` | don't skip this clause when its spell is on cooldown |
| `nopool` | fall through instead of pooling when unaffordable |

## lua

When the vocabulary runs out:

```
[lua:UnitPower("player", 3) > 40 and not IsMounted()]
```

Compiled once and cached, evaluated with read-only access to globals. Errors are
swallowed as false — `/mdsl debug` shows them. Avoid `]` inside the expression;
it ends the condition group early.

---

# Naming spells

Resolution order: **a number is a spell ID**, then an **exact name** from your
spellbook, then a **unique prefix** (`Tiger` finds Tiger's Fury). There is no
alias table — IDs cover every case one would, and prefixes match your own
localized spellbook, so they work on every locale for free.

All three resolve to the same spell, so choosing between them is a question of
room. **Write the full name by default**; it's the only form that's unambiguous
on sight. Drop to a prefix where one is short and obviously what you meant, and
to an ID only when you've run out of characters.

**An ambiguous prefix resolves to nothing, and the clause is skipped in
silence** — no error, just an ability that never comes up. `Mangle` matches Cat
and Bear. `Savage` matches Savage Roar *and* Savage Defense, the passive every
druid learns at level 40, which is the kind of thing you won't think of.

```
/mdsl check Savage      -> ambiguous (matches 2 spells)
/mdsl check Tiger       -> Tiger's Fury
/mdsl explain           -> why the macro on your cursor did what it did
```

## Unit selectors

Stock `@unit` works as always. Two selectors pick a unit by predicate instead:

| | |
|---|---|
| `@lowest` | lowest-health group member (`@lowest:party` to restrict) |
| `@dispel:magic` | first member with a dispellable Magic debuff |

```
/mcast [@lowest,hp<60]Regrowth;[@lowest]Rejuvenation
/mcast [@dispel:magic]Remove Curse
```

This is the one capability an addon fundamentally cannot have: picking a target
from game state and then casting on it is exactly what taint blocks.

## Multi-line macros

Every line runs in the same frame and a press collapses to a single action, so a
multi-line macro casts at most once, and once a line pools the later lines do
nothing. Single-line with `;` is denser anyway.

# The language

The grammar is Blizzard's, unchanged. There are just more conditions.

```
/mcast [cond,cond][cond] Spell; [cond] Other Spell; Fallback
```

- `;` separates **clauses**. The first clause whose conditions pass wins.
- Conditions in one `[...]` group are **AND**'d; multiple groups are **OR**'d.
- A clause with no brackets always passes — use it as the fallback.

`/mcast` (short form `/mc`) is a new command, not a replacement. Your `/cast`
macros are untouched.

Unrecognised conditions go to Blizzard's parser, so `mod:`, `stance:`, `form:`,
`harm`, `combat`, `equipped:`, `stealth` and `group:` all still work.

## Writing a condition

```
name
name:argument
name operator value
noname                     negation
```

Operators are `>` `<` `>=` `<=` `=` `~=`. A value is a plain number, a
percentage (`20%`), or seconds (`4s`).

## Defaults

These keep the macros in [examples.md](examples.md) short.

**A bare condition refers to the clause's own spell.**

```
[nodebuff]Rip     means   [nodebuff:Rip]Rip
```

**A clause skips itself when its spell is on cooldown.** You never need
`[ready:X]`. `[force]` opts out.

**Unit-relative conditions follow the group's unit**, default `target`. `@unit`
sets it. Conditions prefixed `my` always mean you.

## Pooling

When a clause's conditions pass but you can't afford the spell, the engine casts
**nothing** and stops. It does not fall through to something cheaper.

This is how you pool. A feral short on energy for Rake should wait for Rake, not
spend it on Shred. Keep pressing; the press where energy crosses the line fires
it. `[nopool]` opts out.

Procs count: a Clearcasting Shred is affordable at 0 energy.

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

No operator is a presence test. A number compares **stacks**, an `s` suffix
compares **remaining seconds**. An absent aura reads as zero of both, so `<3s`
is the natural "refresh it" test: it covers expiring *and* already gone.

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

`debuff` means *your* debuff. Another druid's Rip must not read as yours. Use
`anydebuff` when any caster will do.

Aura names match the auras actually present, not the spellbook: exact first,
then unique prefix. So `[buff:Clearcast]` finds Clearcasting even though procs
have no spellbook entry. IDs work too.

**A spell does not always name its own aura.** Mangle (Cat) and Mangle (Bear)
both apply a debuff called plain `Mangle`. When neither the exact name nor a
prefix matches, the lookup retries once with the trailing parenthetical
stripped — so `[nodebuff]Mangle (Cat)` finds it, and either form's Mangle
satisfies the other's clause. An aura genuinely named with a suffix, like
Faerie Fire (Feral), still matches exactly and wins first.

That retry needs **balanced** parentheses, so never shorten a name by cutting
into its parenthetical. `Mangle (C` is a perfectly good unique prefix and casts
correctly, but the retry cannot strip `(C`, so the clause stops seeing the plain
`Mangle` debuff. Shorten `Mangle (Cat)` to the spell ID or leave it alone.

Worse, an unbalanced `(` breaks the macro after it as well — see
[Unbalanced parentheses](#unbalanced-parentheses).

## Casting

| | |
|---|---|
| `casting[:name]` | *unit* is casting or channelling |
| `interruptible` | *unit* is casting something interruptible |

`interruptible` reads `UnitCastingInfo`'s `notInterruptible`, which is
unverified on 3.3.5a. If it's absent, this degrades to "is casting".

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
everything listed as it expires. This is what separates a filler from pooling.

Each listed spell is paired with its aura, checked as your buff then as your
debuff on *unit*, by the [same naming rules](#auras) as any other condition.
Costs come from the client, so talents and glyphs are handled. A live proc pays
for this clause's own cast, not for the listed abilities — it gets spent here.

An ability whose aura isn't up at all is **dropped from the plan**, not billed
as due now. Anything in the list that is down and castable was matched by a
clause above the filler; what's left is gated on something `reserve` can't see
— Rip needs five combo points — and budgeting for it deadlocks the list.

The pool is whichever one **this clause's spell** spends: energy for `Shred`,
mana for `Wrath`. Abilities spending anything else are ignored. Only energy
accrues over the plan, at 10/sec; every other pool credits nothing, making the
check a plain budget sum.

So `reserve` suits energy and rarely mana. Failing it means waiting, which pays
off against a 100 cap and does nothing for a pool without one. `[mana>20%]Wrath`
is the better mana idiom.

## Clause modifiers

Not conditions. They configure the clause and always pass. They apply to the
whole clause wherever you put them, including in a group that evaluates false.

| | |
|---|---|
| `force` | don't skip this clause when its spell is on cooldown |
| `nopool` | fall through instead of pooling when unaffordable |

## lua

When the vocabulary runs out:

```
[lua:UnitPower("player", 3) > 40 and not IsMounted()]
```

Compiled once and cached, with read-only access to globals. Errors are swallowed
as false; `/mdsl debug` shows them. Avoid `]` inside the expression — it ends the
condition group early.

---

# Naming spells

Resolution order: **a spell ID**, then an **exact name** from your spellbook,
then a **unique prefix** (`Tiger` finds Tiger's Fury). There is no alias table.

All three resolve to the same spell, so the choice is about room. **Write the
full name by default.** Drop to a prefix where one is short and obvious, and to
an ID only when you've run out of characters.

**An ambiguous prefix resolves to nothing and the clause is skipped in
silence.** No error — just an ability that never comes up. `Mangle` matches Cat
and Bear. `Savage` matches Savage Roar *and* Savage Defense, the passive every
druid learns at 40. Check before you trust a prefix:

```
/mdsl check Savage      -> ambiguous (matches 2 spells)
/mdsl check Tiger       -> Tiger's Fury
/mdsl explain           -> why the macro on your cursor did what it did
```

Passive talents sit in your spellbook and collide like anything else, which
catches the obvious feral shortenings:

| Prefix | Resolves to | Collides with |
|---|---|---|
| `Shr` | nothing | Shredding Attacks |
| `Feroci` | nothing | Ferocity |
| `Ferocio` | Ferocious Bite | — diverges from Ferocity at the 7th character |
| `Savage R` | Savage Roar | — excludes Savage Defense |

## Unbalanced parentheses

Clauses are split on `;` at paren depth zero, so that `[lua:foo(a, b)]` survives
the split intact. The cost is that **one unclosed `(` swallows the rest of the
macro**: depth never returns to zero, no later `;` separates anything, and every
remaining clause is absorbed into the first one's spell text.

```
/mcast [nodebuff]Mangle (C;Shred     one clause, spell "Mangle (C;Shred"
```

That resolves to nothing and the button goes dead — the `Shred` fallback never
gets a chance to run. It is the same silence as an ambiguous prefix, with a
larger blast radius, and it is the reason not to trim a name mid-parenthetical.
`/mdsl explain` shows the clause count, which is the quickest way to spot it.

## Unit selectors

Stock `@unit` works as always. Two more pick a unit by rule:

| | |
|---|---|
| `@lowest` | lowest-health group member (`@lowest:party` to restrict) |
| `@dispel:magic` | first member with a dispellable Magic debuff |

```
/mcast [@lowest,hp<60]Regrowth;[@lowest]Rejuvenation
/mcast [@dispel:magic]Remove Curse
```

## Multi-line macros

A press collapses to a single action, so a multi-line macro casts at most once,
and once a line pools the rest do nothing. Single-line with `;` is denser
anyway.

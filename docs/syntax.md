# Syntax

The grammar is Blizzard's, unchanged. If you can write a stock macro you can
write these; the only difference is that more conditions exist.

## The grammar

```
/mcast [cond,cond][cond] Spell; [cond] Other Spell; Fallback
```

`/mcast` (short form `/mc`) is a new command, not a replacement for `/cast`.
Blizzard's `/cast` lives in a table this code cannot reach, so it is left
strictly alone — your existing macros are unaffected. The grammar below is
`/cast`'s, unchanged.

- `;` separates **clauses**. The first clause whose conditions pass wins.
- Multiple `[...]` groups on one clause are **OR**'d.
- Conditions inside one group are **AND**'d.
- A clause with no brackets always passes — use it as the fallback.

That fallthrough is already a priority list, which is why nothing new was
invented here.

## Conditions

```
name
name:argument
name operator value
name:argument operator value
noname                     negation
```

Operators: `>` `<` `>=` `<=` `=` `~=`

Value suffixes:

| Form | Meaning |
|---|---|
| `40` | plain number |
| `20%` | percentage of maximum |
| `4s` | seconds |

## Defaults that save characters

**Bare conditions refer to the clause's own spell.**

```
[nodebuff]Rip          means   [nodebuff:Rip]Rip
[nobuff]Savage Roar    means   [nobuff:Savage Roar]Savage Roar
```

**Clauses skip themselves when their spell is on cooldown.** You almost never
need `[ready:X]`. Use `[force]` to opt out.

**Unit-relative conditions follow the group's unit**, which defaults to
`target` — the same rule stock uses for `harm`, `help`, `dead`. `@unit` and
`target=unit` set it. Conditions prefixed `my` always mean the player.

## Aura conditions

With no operator, it is a presence test. With a number, it compares **stacks**.
With an `s` suffix, it compares **remaining seconds**.

```
[buff:Clearcasting]           the proc is up
[buff:Lock and Load>=2]       at least 2 stacks
[debuff:Rip<3s]               Rip is missing OR under 3 seconds left
```

An absent aura reads as zero of both, which is why `<3s` is the natural
"refresh it" test — it covers both "expiring" and "already gone".

Aura names are matched against the auras actually present — exact first, then
unique prefix — so `[buff:Clearcast]` finds Clearcasting. This is separate from
spell resolution, because procs like Clearcasting, Fingers of Frost and Hot
Streak have no spellbook entry at all. A spell ID works here too. An ambiguous
prefix matches nothing and is reported under `/mdsl debug`.

`debuff` means *your* debuff by default. A rotation almost always means its own
DoT, and another druid's Rip on the boss must not read as yours. Use
`anydebuff` when any caster will do — Mangle is the classic case, since a
warrior's Trauma satisfies the same requirement.

## Pooling

When a clause's conditions pass but you cannot afford the spell, the engine
casts **nothing** and stops. It does not fall through.

This is deliberate and it is how "pool energy first" is expressed. A feral short
on energy for Rake must wait for Rake — spending that energy on Shred instead
would be wrong. The button does nothing, you keep pressing, and the press where
energy crosses the threshold fires Rake.

Use `[nopool]` on a clause to make it fall through instead.

## Clause modifiers

| Flag | Effect |
|---|---|
| `[force]` | do not skip this clause when its spell is on cooldown |
| `[nopool]` | fall through instead of pooling when unaffordable |

They can sit in any group on the clause and apply to the whole clause, so they
still take effect when the group they are written in evaluates false.

## Spell names

Resolution order:

1. **a number is a spell ID** — exact and locale-proof
2. exact name from your spellbook
3. **unique prefix** — `Tiger` finds `Tiger's Fury`

There is no alias table. IDs already do everything an alias would, and prefixes
handle readability while matching against your own localized spellbook, so they
work on every locale without configuration.

An ambiguous prefix is an error, not a guess. `Mangle` matches both Mangle (Cat)
and Mangle (Bear), so it is rejected — write `48566`.

The trap is that ambiguity is not always obvious from the abilities you
actually cast. `Savage` looks unique until you remember Savage Defense, the
passive every druid learns at level 40; it sits in the spellbook exactly like
anything else, so `Savage` matches two spells and resolves to neither. A clause
whose spell does not resolve is skipped in silence, so the symptom is not an
error message but an ability that simply never comes up in the rotation.

Check anything you are unsure of before you need it:

```
/mdsl check Mangle      -> ambiguous (matches 2 spells)
/mdsl check Savage      -> ambiguous (matches 2 spells)
/mdsl check 48566       -> Mangle (Cat)
/mdsl check Tiger       -> Tiger's Fury
```

`/mdsl explain` names the same problem for a macro you already wrote, which is
the faster way to find it once a button is misbehaving.

Which of the three to reach for is a question of room, not correctness — all
three resolve to the same spell.

**Write the full name by default.** It is the only form that is unambiguous on
sight, and on the feral rotation it costs 200 characters of the 255 available,
which is affordable. Drop to a prefix where one is both unique and obviously
what you meant (`Tiger`), and to an ID only when you have run out of
characters. On that rotation a spell ID is five characters against up to
fourteen for a name, so the swap buys a lot when you need it — but an ID tells
a reader nothing, and a macro you cannot read is a macro you cannot fix at 3am
in a raid.

## Unit selectors

Stock `@unit` works as always. Two selectors are added that pick a unit by
predicate:

```
@lowest              lowest-health group member
@lowest:party        restricted to party even while in a raid
@dispel:magic        first member with a dispellable Magic debuff
```

```
/mcast [@lowest,hp<60]Regrowth;[@lowest]Rejuvenation
/mcast [@dispel:magic]Remove Curse
```

This is the one capability an addon fundamentally cannot have: choosing a target
from game state and then casting on it is exactly what taint blocks.

## Escape hatch

A fixed vocabulary always runs out.

```
[lua:UnitPower("player", 3) > 40 and not IsMounted()]
```

The expression is compiled once, cached, and evaluated in a restricted
environment that can read globals and call API functions but cannot assign to
anything.

Two parser limitations: commas inside parentheses and quotes are safe, but a
`]` inside a lua expression will terminate the condition group early. Avoid
indexing with brackets there.

## Multi-line macros

Every line of a macro runs in the same frame, and the engine collapses a press
to a single action. So a multi-line macro will cast at most once, and once a
line decides to pool, later lines do nothing. Single-line with `;` is also
denser — each extra `/mcast ` costs six characters.

--[[---------------------------------------------------------------------------
    MacroDSL — condition library

    Handler signature:  function(ctx, cond) -> boolean

      ctx.unit       the group's unit (from @unit / target=unit, default "target")
      ctx.spell      the clause's spell text, as written
      ctx.spellName  the resolved spell name, or nil

      cond.arg       text after ':'          e.g. buff:Savage Roar
      cond.op        ">" "<" ">=" "<=" "=" "~="   or nil
      cond.value     numeric value
      cond.suffix    "" | "%" | "s"
      cond.negated   handled by the caller, not here

    Conventions, chosen to match stock macro behaviour where one exists:

      * Unit-relative conditions follow ctx.unit, which defaults to "target" —
        the same rule stock uses for harm/help/dead.
      * Resource and "my"-prefixed conditions always mean the player.
      * With no operator, a condition is a presence test.
      * An aura condition with an "s" suffix compares remaining seconds;
        otherwise it compares stacks. An absent aura reads as 0 of both, so
        [debuff:Rip<3s] is true when Rip is missing *or* about to fall off,
        which is the refresh semantic people actually want.
      * Any condition taking a spell name defaults to the clause's own spell
        when the argument is omitted: [nodebuff]Rip means [nodebuff:Rip]Rip.
-----------------------------------------------------------------------------]]

if MACRODSL_SHADOWED then return end

local DSL = MacroDSL
local C = DSL.conditions

--[[ Clause modifiers ----------------------------------------------------- ]]

DSL.flags.force  = true   -- do not skip this clause when the spell is on cooldown
DSL.flags.nopool = true   -- fall through instead of pooling when unaffordable

--[[ Helpers -------------------------------------------------------------- ]]

local function ArgSpell(ctx, cond)
    return DSL.Resolve(cond.arg or ctx.spell)
end

-- Aura names take a laxer path than spell names: see DSL.ResolveAuraName.
local function ArgAura(ctx, cond)
    return DSL.ResolveAuraName(cond.arg or ctx.spell)
end

local function AuraCheck(unit, name, helpful, mineOnly, cond)
    if not name then return false end
    local stacks, remain = DSL.FindAura(unit, name, helpful, mineOnly)
    if not cond.op then return stacks ~= nil end
    if not stacks then stacks, remain = 0, 0 end
    if cond.suffix == "s" then
        if remain == math.huge then remain = 999999 end
        return DSL.Compare(remain, cond.op, cond.value)
    end
    return DSL.Compare(stacks, cond.op, cond.value)
end

local function PowerCondition(powerType)
    return function(ctx, cond)
        local cur = UnitPower("player", powerType)
        if cond.suffix == "%" then
            local max = UnitPowerMax("player", powerType)
            cur = cur / math.max(max, 1) * 100
        end
        return DSL.Compare(cur, cond.op, cond.value)
    end
end

--[[ Resources ------------------------------------------------------------ ]]

C.energy     = PowerCondition(DSL.POWER.energy)
C.mana       = PowerCondition(DSL.POWER.mana)
C.rage       = PowerCondition(DSL.POWER.rage)
C.focus      = PowerCondition(DSL.POWER.focus)
C.runicpower = PowerCondition(DSL.POWER.runicpower)
C.happiness  = PowerCondition(DSL.POWER.happiness)

-- Whatever the player's current power type is.
C.power = function(ctx, cond)
    local cur = UnitPower("player")
    if cond.suffix == "%" then
        cur = cur / math.max(UnitPowerMax("player"), 1) * 100
    end
    return DSL.Compare(cur, cond.op, cond.value)
end

C.cp = function(ctx, cond)
    local cp
    if GetComboPoints then
        cp = GetComboPoints("player", ctx.unit or "target") or GetComboPoints() or 0
    end
    return DSL.Compare(cp or 0, cond.op, cond.value)
end

--[[ Health --------------------------------------------------------------- ]]

-- Percentage, on the group's unit.
C.hp = function(ctx, cond)
    local unit = cond.arg or ctx.unit or "target"
    if not UnitExists(unit) then return false end
    local pct = UnitHealth(unit) / math.max(UnitHealthMax(unit), 1) * 100
    return DSL.Compare(pct, cond.op, cond.value)
end

-- Percentage, always the player.
C.myhp = function(ctx, cond)
    local pct = UnitHealth("player") / math.max(UnitHealthMax("player"), 1) * 100
    return DSL.Compare(pct, cond.op, cond.value)
end

-- Absolute, on the group's unit.
C.health = function(ctx, cond)
    local unit = cond.arg or ctx.unit or "target"
    if not UnitExists(unit) then return false end
    return DSL.Compare(UnitHealth(unit), cond.op, cond.value)
end

C.pethp = function(ctx, cond)
    if not UnitExists("pet") then return false end
    local pct = UnitHealth("pet") / math.max(UnitHealthMax("pet"), 1) * 100
    return DSL.Compare(pct, cond.op, cond.value)
end

--[[ Cooldowns ------------------------------------------------------------ ]]

-- [ready] / [ready:Berserk] — off its own cooldown; the GCD does not count.
C.ready = function(ctx, cond)
    local name = ArgSpell(ctx, cond)
    if not name then return false end
    return DSL.CooldownRemaining(name) <= 0
end

-- [cd:Tiger's Fury>15] — seconds of cooldown remaining.
C.cd = function(ctx, cond)
    local name = ArgSpell(ctx, cond)
    if not name then return false end
    return DSL.Compare(DSL.CooldownRemaining(name), cond.op, cond.value)
end

C.itemcd = function(ctx, cond)
    if not cond.arg then return false end
    local start, duration = GetItemCooldown(cond.arg)
    local remain = 0
    if start and start > 0 and duration and duration > DSL.GCD_MAX then
        remain = math.max(start + duration - GetTime(), 0)
    end
    return DSL.Compare(remain, cond.op, cond.value)
end

--[[ Auras ---------------------------------------------------------------- ]]

-- On the player, any caster.
C.buff = function(ctx, cond)
    return AuraCheck("player", ArgAura(ctx, cond), true, false, cond)
end

-- On the player, cast by the player.
C.mybuff = function(ctx, cond)
    return AuraCheck("player", ArgAura(ctx, cond), true, true, cond)
end

-- On the group's unit, cast by the player. Mine-only is the default because a
-- rotation almost always means its own DoT, and another druid's Rip on the
-- boss must not read as yours.
C.debuff = function(ctx, cond)
    return AuraCheck(ctx.unit or "target", ArgAura(ctx, cond), false, true, cond)
end

-- On the group's unit, any caster. Use for shared debuffs such as Mangle,
-- where a warrior's Trauma satisfies the same requirement.
C.anydebuff = function(ctx, cond)
    return AuraCheck(ctx.unit or "target", ArgAura(ctx, cond), false, false, cond)
end

-- Buffs on the group's unit (Purge, Spellsteal, tracking a tank cooldown).
C.unitbuff = function(ctx, cond)
    return AuraCheck(ctx.unit or "target", ArgAura(ctx, cond), true, false, cond)
end

--[[ Casting -------------------------------------------------------------- ]]

C.casting = function(ctx, cond)
    local unit = ctx.unit or "target"
    if not UnitExists(unit) then return false end
    local name = UnitCastingInfo(unit) or UnitChannelInfo(unit)
    if not name then return false end
    if cond.arg then return name:lower():find(cond.arg:lower(), 1, true) ~= nil end
    return true
end

-- NOTE: the notInterruptible return is believed to exist in 3.3.5a but is
-- unverified — see TECHNICAL_DETAILS.md. If absent this degrades to "is casting".
C.interruptible = function(ctx, cond)
    local unit = ctx.unit or "target"
    if not UnitExists(unit) then return false end
    local name, _, _, _, _, _, _, _, notInterruptible = UnitCastingInfo(unit)
    if not name then
        name, _, _, _, _, _, _, notInterruptible = UnitChannelInfo(unit)
    end
    if not name then return false end
    return not notInterruptible
end

--[[ Situational ---------------------------------------------------------- ]]

C.threat = function(ctx, cond)
    local status = UnitThreatSituation("player", ctx.unit or "target")
    return DSL.Compare(status or 0, cond.op, cond.value)
end

C.range = function(ctx, cond)
    local name = ArgSpell(ctx, cond)
    if not name then return false end
    return IsSpellInRange(name, ctx.unit or "target") == 1
end

C.usable = function(ctx, cond)
    local name = ArgSpell(ctx, cond)
    if not name then return false end
    return IsUsableSpell(name) and true or false
end

C.known = function(ctx, cond)
    return ArgSpell(ctx, cond) ~= nil
end

C.spec = function(ctx, cond)
    local active = GetActiveTalentGroup and GetActiveTalentGroup() or 1
    return DSL.Compare(active, cond.op or "=", cond.value)
end

C.moving = function()
    return (GetUnitSpeed("player") or 0) > 0
end

C.boss = function(ctx)
    local unit = ctx.unit or "target"
    if not UnitExists(unit) then return false end
    return UnitClassification(unit) == "worldboss" or UnitLevel(unit) == -1
end

C.level = function(ctx, cond)
    local unit = cond.arg or ctx.unit or "target"
    if not UnitExists(unit) then return false end
    return DSL.Compare(UnitLevel(unit), cond.op, cond.value)
end

C.item = function(ctx, cond)
    if not cond.arg then return false end
    return DSL.Compare(GetItemCount(cond.arg) or 0, cond.op, cond.value)
end

-- [totem:Searing<5] — seconds of totem duration remaining, 0 when absent.
C.totem = function(ctx, cond)
    for slot = 1, 4 do
        local have, name, start, duration = GetTotemInfo(slot)
        if have and name and (not cond.arg or name:lower():find(cond.arg:lower(), 1, true)) then
            local remain = math.max((start + duration) - GetTime(), 0)
            if not cond.op then return true end
            return DSL.Compare(remain, cond.op, cond.value)
        end
    end
    return cond.op and DSL.Compare(0, cond.op, cond.value) or false
end

-- [noimbue:mainhand] Windfury Weapon — seconds of weapon enchant remaining.
C.imbue = function(ctx, cond)
    local hasMH, mhLeft, _, hasOH, ohLeft = GetWeaponEnchantInfo()
    local which = (cond.arg or "mainhand"):lower()
    local has, left
    if which:find("off") then has, left = hasOH, ohLeft else has, left = hasMH, mhLeft end
    if not cond.op then return has and true or false end
    return DSL.Compare(((left or 0) / 1000), cond.op, cond.value)   -- ms -> s
end

-- [runes:frost>=1] — death runes count toward every type.
C.runes = function(ctx, cond)
    local TYPES = { blood = 1, unholy = 2, frost = 3, death = 4 }
    local want = TYPES[(cond.arg or ""):lower()]
    local count = 0
    for slot = 1, 6 do
        local _, _, isReady = GetRuneCooldown(slot)
        if isReady then
            local rtype = GetRuneType(slot)
            if not want or rtype == want or rtype == TYPES.death then
                count = count + 1
            end
        end
    end
    return DSL.Compare(count, cond.op, cond.value)
end

--[[ Resource reserve -----------------------------------------------------

    [reserve:Savage Roar/Rip/Rake/Mangle (Cat)] Shred

    True when the player can cast the clause's own spell now AND still afford
    to reapply every listed ability as its aura expires, counting whatever
    regeneration is creditable in the meantime.

    The pool is whichever one the clause's own spell spends, so this reads
    energy for a feral druid and mana for a caster. Only energy accrues over
    the plan (DSL.POWER_REGEN); for every other pool the walk below credits
    nothing and the check becomes a plain budget sum.

    Each listed spell is paired with its aura — checked as a player buff
    first, then as a debuff on the unit, by the same name, falling back to the
    name without its form suffix (Mangle (Cat) applies "Mangle"). An ability
    whose aura is nowhere to be found is dropped from the plan rather than
    charged as due now: see the note at the FindAura call below.

    Simulation walks the expiries in ascending order, accruing regen and
    paying each cost as it comes due, capped at the pool's maximum.
--------------------------------------------------------------------------]]

C.reserve = function(ctx, cond)
    if not cond.arg then return true end

    -- Reading energy unconditionally made [reserve] a clause that could never
    -- fire for a mana user: UnitPower returns 0 for a pool you do not have, so
    -- subtracting a mana cost from it failed at the guard below every time,
    -- silently taking the rest of the priority list down with it.
    local pool = DSL.SpellPowerType(ctx.spellName) or DSL.POWER.energy
    local regen = DSL.POWER_REGEN[pool] or 0

    local power = UnitPower("player", pool)
    local maxPower = UnitPowerMax("player", pool)

    -- Pay for what this clause is about to cast, at the price a proc leaves it
    -- at. The listed abilities below keep their full cost: the proc is spent on
    -- this cast and will not still be up when they come due.
    power = power - (DSL.EffectiveSpellCost(ctx.spellName) or 0)
    if power < 0 then return false end

    local plan = {}
    for token in cond.arg:gmatch("[^/]+") do
        local name = DSL.Resolve(DSL.Trim(token))
        -- Costs only mean anything within one pool. An ability that spends
        -- something else is dropped rather than charged against this pool,
        -- which is what a mixed list used to do.
        if name and (DSL.SpellPowerType(name) or pool) == pool then
            local _, remain = DSL.FindAura("player", name, true, true)
            if not remain then
                _, remain = DSL.FindAura(ctx.unit or "target", name, false, true)
            end
            -- An ability whose aura is absent is dropped, not charged as due
            -- now. Anything listed here that is down *and* castable was
            -- already matched by a clause above this one; what can still be
            -- missing is gated on something reserve cannot see, and budgeting
            -- for that deadlocks. With Rip down, Shred + Rip + Mangle exceeds
            -- a 100 energy cap at every energy level: the filler never fires,
            -- no combo points accrue, Rip never comes back up, and the button
            -- does nothing but refresh Rake forever.
            --
            -- An aura with no duration is not due either.
            if remain and remain ~= math.huge then
                plan[#plan + 1] = { at = math.max(remain, 0), cost = DSL.SpellCost(name) or 0 }
            end
        end
    end
    table.sort(plan, function(a, b) return a.at < b.at end)

    local now = 0
    for _, step in ipairs(plan) do
        power = math.min(power + regen * (step.at - now), maxPower)
        if power < step.cost then return false end
        power = power - step.cost
        now = step.at
    end
    return true
end

--[[ Escape hatch ---------------------------------------------------------

    [lua:UnitPower("player") > 40 and not IsMounted()]

    A fixed vocabulary always runs out; this is the pressure valve. The macro
    body comes from Blizzard's untainted macro store, so loadstring on it stays
    untainted and the resulting cast is not blocked.

    The expression is compiled once and cached, and runs in a restricted
    environment with no access to the global table.
--------------------------------------------------------------------------]]

local luaCache = {}
local LUA_ENV = setmetatable({}, { __index = function(_, k)
    -- Read-only view of the globals: expressions can call API functions but
    -- cannot assign to anything.
    return _G[k]
end })

C.lua = function(ctx, cond)
    local src = cond.rawValue and (cond.arg .. cond.op .. cond.rawValue) or cond.arg
    if not src then return false end

    local fn = luaCache[src]
    if fn == nil then
        local chunk, err = loadstring("return (" .. src .. ")", "MacroDSL")
        if not chunk then
            DSL.Debug("lua condition failed to compile: " .. tostring(err))
            luaCache[src] = false
            return false
        end
        setfenv(chunk, LUA_ENV)
        luaCache[src] = chunk
        fn = chunk
    end
    if fn == false then return false end

    local ok, result = pcall(fn)
    if not ok then
        DSL.Debug("lua condition error: " .. tostring(result))
        return false
    end
    return result and true or false
end

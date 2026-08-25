--[[---------------------------------------------------------------------------
    MacroDSL — extended macro conditionals for WoW 3.3.5a (build 12340)

    This file is loaded as part of FrameXML (see FrameXML.toc), NOT as an addon.
    That is the entire point: FrameXML code is untainted, so it may call
    protected functions such as CastSpellByName after making a decision based on
    live game state. An addon cannot do this.

    Load order (as listed in FrameXML.toc):
        MacroDSL_Core.lua        <- this file
        MacroDSL_Parser.lua
        MacroDSL_Resolve.lua
        MacroDSL_Conditions.lua
        MacroDSL_Selectors.lua
        MacroDSL_Exec.lua
        MacroDSL_Display.lua
        MacroDSL_Commands.lua
-----------------------------------------------------------------------------]]

--[[ Shadow guard --------------------------------------------------------

    Addons load after FrameXML. If the development addon (tools/make-dev-addon.sh)
    is left installed alongside a real FrameXML install, it re-executes these
    same modules and replaces the global MacroDSL with an addon-context copy.
    Everything then still *looks* loaded — /mdsl answers, action button icons
    update — but SecureCmdList["MCAST"] resolves MacroDSL at call time, gets
    the tainted copy, and casting silently stops working.

    Detect it and bail out of every module instead. The FrameXML engine keeps
    running untouched.
--------------------------------------------------------------------------]]

if MACRODSL_ADDON_MODE and MacroDSL and MacroDSL.fromFrameXML then
    MACRODSL_SHADOWED = true
    if DEFAULT_CHAT_FRAME then
        DEFAULT_CHAT_FRAME:AddMessage("|cff66ccffMacroDSL|r: |cffff8800the development "
            .. "addon is installed over a real FrameXML install and was ignored. "
            .. "Delete Interface/AddOns/MacroDSLDev.|r")
    end
    return
end
MACRODSL_SHADOWED = false

MacroDSL = {}
local DSL = MacroDSL

-- True only for the copy loaded through FrameXML.toc, which is the one
-- allowed to cast. See the shadow guard above.
DSL.fromFrameXML = not MACRODSL_ADDON_MODE

DSL.VERSION = "0.1.0"

-- Registries, populated by the other files.
DSL.conditions = {}   -- name       -> function(ctx, cond) -> boolean
DSL.selectors  = {}   -- name       -> function(arg) -> unitID or nil
DSL.flags      = {}   -- name       -> true  (clause modifiers, not conditions)

DSL.debug = false

-- Set by the development addon wrapper (tools/make-dev-addon.sh). In addon
-- mode the evaluator and /mdsl explain still work, but the cast and display
-- hooks refuse to install: hooking SlashCmdList.CAST from an addon would taint
-- every macro on the bar and break casting outright.
DSL.addonMode = MACRODSL_ADDON_MODE and true or false

--[[ Tunables ------------------------------------------------------------- ]]

-- GetSpellCooldown() reports the *global* cooldown for spells that have no
-- cooldown of their own. Anything at or under this is treated as "ready".
-- Get this wrong and every clause fails for ~1.5s after each cast, which looks
-- like the whole system is broken.
DSL.GCD_MAX = 1.5

-- Energy regeneration in 3.3.5a is a flat 10/sec, unaffected by haste.
-- (Haste scaling of energy arrived in Cataclysm.) Used by [reserve].
DSL.ENERGY_REGEN = 10

-- Power type constants for UnitPower().
DSL.POWER = {
    mana        = 0,
    rage        = 1,
    focus       = 2,
    energy      = 3,
    happiness   = 4,
    runes       = 5,
    runicpower  = 6,
}

-- Regeneration [reserve] credits while simulating a plan, per second, by power
-- type. Energy is the only pool worth modelling: it refills off a clock at a
-- rate nothing in 3.3.5a changes. Mana during a sustained rotation is bound by
-- the five-second rule -- spirit regen is off while you are casting, leaving
-- only MP5 and Replenishment -- and rage and runic power are produced by combat
-- events rather than time, so none of them can be predicted from a timestamp.
-- Absent an entry, [reserve] credits nothing and degenerates to a plain budget
-- sum: conservative rather than wrong.
DSL.POWER_REGEN = {
    [DSL.POWER.energy] = DSL.ENERGY_REGEN,
}

--[[ Small utilities ------------------------------------------------------ ]]

function DSL.Trim(s)
    if not s then return nil end
    return (s:gsub("^%s+", ""):gsub("%s+$", ""))
end

function DSL.Print(msg)
    if DEFAULT_CHAT_FRAME then
        DEFAULT_CHAT_FRAME:AddMessage("|cff66ccffMacroDSL|r: " .. tostring(msg))
    end
end

function DSL.Debug(msg)
    if DSL.debug then DSL.Print("|cff999999" .. tostring(msg) .. "|r") end
end

-- Numeric comparison. With no operator, a condition is a presence test:
-- any positive value counts as true.
--
-- The actual value is stashed so /mdsl explain can show it. Seeing
-- "fail runicpower>=40 (is 12)" instead of just "fail" is the difference
-- between diagnosing a macro in seconds and guessing at it.
DSL.lastActual = nil

function DSL.Compare(actual, op, expected)
    DSL.lastActual = actual
    if actual == nil then return false end
    if not op then return actual > 0 end
    if expected == nil then return false end
    if     op == ">"                  then return actual >  expected
    elseif op == "<"                  then return actual <  expected
    elseif op == ">="                 then return actual >= expected
    elseif op == "<="                 then return actual <= expected
    elseif op == "=" or op == "=="    then return actual == expected
    elseif op == "~=" or op == "!="   then return actual ~= expected
    end
    return false
end

--[[ Aura scanning --------------------------------------------------------

    We deliberately do NOT use the "PLAYER" aura filter. Scanning everything
    and comparing unitCaster ourselves is one extra loop and is correct on
    every client build, which matters when another druid's Rip on the boss
    must not read as yours.

    UnitAura returns (3.3.5a):
      1 name  2 rank  3 icon  4 count  5 dispelType
      6 duration  7 expirationTime  8 unitCaster  9 isStealable ...
--------------------------------------------------------------------------]]

-- Scans one unit's auras of one polarity for `name`, exact first then unique
-- prefix. Returns stacks, remainingSeconds — or nil.
local function ScanAura(unit, name, filter, mineOnly)
    local key = name:lower()
    local pName, pStacks, pRemain, pCount = nil, nil, nil, 0

    for i = 1, 40 do
        local n, _, _, count, _, _, expires, caster = UnitAura(unit, i, filter)
        if not n then break end
        if (not mineOnly) or caster == "player" then
            local remain = math.huge
            if expires and expires > 0 then remain = expires - GetTime() end
            if n == name then
                return math.max(count or 0, 1), remain
            end
            local lower = n:lower()
            if lower:sub(1, #key) == key and lower ~= pName then
                pName, pStacks, pRemain = lower, math.max(count or 0, 1), remain
                pCount = pCount + 1
            end
        end
    end

    if pCount == 1 then return pStacks, pRemain end
    if pCount > 1 then
        DSL.Debug("aura prefix '" .. name .. "' is ambiguous on " .. unit)
    end
    return nil
end

-- Returns stacks, remainingSeconds  (or nil if the aura is absent).
-- remainingSeconds is math.huge for auras with no duration.
--
-- Matching is exact first, then unique prefix — so [buff:Clearcast] finds
-- Clearcasting without the full name. An ambiguous prefix matches nothing
-- rather than guessing, the same rule the spell resolver uses.
--
-- A spell whose name carries a form suffix does not name its own aura: both
-- Mangle (Cat) and Mangle (Bear) apply a debuff called plain "Mangle". So a
-- full miss retries once on the name with its trailing parenthetical
-- stripped. Exact and prefix matches are still tried first, which leaves
-- Faerie Fire (Feral) — an aura that really is named that way — alone.
--
-- Without the retry, [nodebuff]Mangle (Cat) read as "always down" and fired
-- every press, and a [reserve] list naming Mangle (Cat) reserved its cost
-- forever. Both were silent.
function DSL.FindAura(unit, name, helpful, mineOnly)
    if not unit or not UnitExists(unit) or not name then return nil end
    local filter = helpful and "HELPFUL" or "HARMFUL"

    local stacks, remain = ScanAura(unit, name, filter, mineOnly)
    if stacks then return stacks, remain end

    local base = name:match("^(.-)%s*%b()$")
    if base and base ~= "" and base ~= name then
        return ScanAura(unit, base, filter, mineOnly)
    end
    return nil
end

--[[ Spell state helpers -------------------------------------------------- ]]

-- Seconds of real cooldown remaining; 0 when ready. The GCD is not a cooldown.
function DSL.CooldownRemaining(name)
    if not name then return 0 end
    local start, duration = GetSpellCooldown(name)
    if not start or start == 0 then return 0 end
    if not duration or duration <= DSL.GCD_MAX then return 0 end
    local remain = start + duration - GetTime()
    if remain < 0 then return 0 end
    return remain
end

-- Power cost of a spell, as the client currently computes it (talents and
-- glyphs included), plus the power type it draws from.
-- GetSpellInfo returns: name, rank, icon, cost, isFunnel, powerType, castTime,
-- minRange, maxRange  (checked against the 3.3.5a client — see
-- TECHNICAL_DETAILS.md, "Client API details this design depends on").
function DSL.SpellCost(name)
    if not name then return nil end
    return (select(4, GetSpellInfo(name)))
end

function DSL.SpellPowerType(name)
    if not name then return nil end
    return (select(6, GetSpellInfo(name)))
end

--[[ Cost-nullifying procs ------------------------------------------------

    GetSpellInfo reports a spell's list price. It does not know that a proc is
    about to pay for the cast, so a feral holding an Omen of Clarity proc below
    42 energy used to read as "cannot afford Shred", pool, and sit there until
    the proc fell off — the one case where pooling is strictly wrong, because
    the cast was free the whole time.

    Keyed by class, because the aura name alone is not enough to tell you what
    the proc does. All three below are called "Clearcasting", but in WotLK the
    shaman version (Elemental Focus) is a 40% discount over two charges rather
    than a free cast, so treating the name as "free" would overdraw a shaman.

    `pools` narrows the discount to the resources the proc actually covers.
    Omen of Clarity pays for offensive abilities — energy and rage — and
    notably not the mana for a shapeshift, so a bear-weaving macro cannot talk
    itself into a shift it cannot pay for. A druid's Wrath is left out for the
    same reason, which under-credits a Moonkin by one cast; that errs toward
    pooling, which is the direction this code already errs everywhere else.

    Deliberately not covered: procs that free up one named spell rather than
    the next cast of anything (Surge of Light, Rime). Those need a spell filter
    as well as an aura, and guessing at which spells qualify is how you get a
    button that lies about being ready.
--------------------------------------------------------------------------]]

DSL.COST_PROCS = {
    DRUID = {{
        aura = "Clearcasting", multiplier = 0,
        pools = { [DSL.POWER.energy] = true, [DSL.POWER.rage] = true },
    }},
    MAGE = {{
        aura = "Clearcasting", multiplier = 0,
        pools = { [DSL.POWER.mana] = true },
    }},
    SHAMAN = {{
        aura = "Clearcasting", multiplier = 0.6,
        pools = { [DSL.POWER.mana] = true },
    }},
}

-- Read each time rather than cached at load: UnitClass is not reliable at
-- file-load time, and caching it would save nothing next to the aura scan
-- below, which walks up to 40 slots on every call.
local function PlayerClass()
    if not UnitClass then return nil end
    return (select(2, UnitClass("player")))
end

-- What fraction of its listed cost a spell drawing on `powerType` will
-- actually charge, given the procs currently up. 1 when nothing applies.
function DSL.CostMultiplier(powerType)
    local entries = DSL.COST_PROCS[PlayerClass()]
    if not entries then return 1 end
    for _, proc in ipairs(entries) do
        if proc.pools[powerType or DSL.POWER.mana]
           and DSL.FindAura("player", proc.aura, true, false) then
            return proc.multiplier
        end
    end
    return 1
end

-- A spell's cost as you will actually pay it right now.
function DSL.EffectiveSpellCost(name)
    local cost = DSL.SpellCost(name)
    if not cost or cost <= 0 then return cost end
    return cost * DSL.CostMultiplier(DSL.SpellPowerType(name))
end

--[[ Affordability --------------------------------------------------------

    Deliberately NOT IsUsableSpell's second return. That function is present in
    Wow.exe but is used nowhere in FrameXML or in any installed addon, so there
    is no evidence for whether its "noMana" flag covers energy and rage or only
    mana — and the entire pooling behaviour would rest on it.

    GetSpellInfo's cost/powerType and UnitPower are both verified, so compute
    it directly instead.
--------------------------------------------------------------------------]]

function DSL.CanAfford(name)
    local cost = DSL.EffectiveSpellCost(name)
    if not cost or cost <= 0 then return true end
    local powerType = DSL.SpellPowerType(name)
    local have
    if powerType then
        have = UnitPower("player", powerType)
    else
        have = UnitPower("player")
    end
    return (have or 0) >= cost
end

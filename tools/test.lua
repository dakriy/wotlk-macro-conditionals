--[[---------------------------------------------------------------------------
    MacroDSL — headless test harness

    Runs the parser and evaluator under Lua 5.1 against stubbed WoW APIs, so
    the decision logic can be exercised without a game client.

        cd wotlk-macro-conditionals && lua5.1 tools/test.lua

    This verifies the logic, not the integration. Everything that only exists
    inside the client — taint, protected functions, MPQ loading, the
    GetMacroSpell override — is covered in TECHNICAL_DETAILS.md and has to be
    tested in game.
-----------------------------------------------------------------------------]]

--[[ Mock game state ------------------------------------------------------ ]]

local now = 1000

local state = {
    energy = 100, maxEnergy = 100,
    mana = 10000, maxMana = 10000,
    rage = 0, maxRage = 100,
    cp = 0,
    health = { player = 100, target = 100 },
    maxHealth = { player = 100, target = 100 },
    -- [unit][auraName] = { stacks, remaining, mine, helpful }
    auras = { player = {}, target = {} },
    cooldowns = {},          -- spell -> seconds remaining
}

-- Snapshotted before anything runs, so the reset() self-test below compares
-- against the literal above rather than against a second copy of it that
-- could drift. Add a field to `state` and forget it in reset() and that test
-- fails, which is the only thing standing between here and order-dependent
-- tests that pass until someone moves a block.
local function DeepCopy(v)
    if type(v) ~= "table" then return v end
    local out = {}
    for k, inner in pairs(v) do out[k] = DeepCopy(inner) end
    return out
end

local function DeepEqual(a, b, path)
    path = path or "state"
    if type(a) ~= type(b) then return false, path .. ": type" end
    if type(a) ~= "table" then
        if a ~= b then
            return false, path .. ": " .. tostring(b) .. " ~= " .. tostring(a)
        end
        return true
    end
    for k in pairs(a) do
        local ok, why = DeepEqual(a[k], b[k], path .. "." .. tostring(k))
        if not ok then return false, why end
    end
    for k in pairs(b) do
        if a[k] == nil then return false, path .. "." .. tostring(k) .. ": left behind" end
    end
    return true
end

local PRISTINE = DeepCopy(state)

local COST = {
    ["Tiger's Fury"] = 0, ["Berserk"] = 0, ["Savage Roar"] = 25,
    ["Rip"] = 30, ["Rake"] = 40, ["Mangle (Cat)"] = 45, ["Shred"] = 60, ["Ferocious Bite"] = 35,
    -- Bear weaving. Enrage is free and is what fixes a rage-starved weave.
    -- Maul is cheaper than Lacerate here because a feral DPS build takes
    -- Ferocity, which is what makes it reachable as the last filler.
    ["Mangle (Bear)"] = 20, ["Lacerate"] = 13, ["Maul"] = 10,
    ["Swipe (Bear)"] = 20, ["Enrage"] = 0,
    ["Cat Form"] = 122, ["Dire Bear Form"] = 122,
    -- Mana spells, for the non-energy [reserve] path. Moonfire doubles as the
    -- mixed-pool case: a druid can list it alongside energy abilities.
    ["Moonfire"] = 500, ["Insect Swarm"] = 400, ["Wrath"] = 300,
}

-- "Savage Defense" is here because every druid learns it as a passive at level
-- 40, which is exactly why "Savage" is NOT a usable prefix for Savage Roar. It
-- was missing from this list once, and the feral example macro shipped for a
-- while with a Savage Roar clause that silently never fired.
local SPELLBOOK = {
    "Tiger's Fury", "Berserk", "Savage Roar", "Savage Defense", "Rip", "Rake",
    "Mangle (Cat)", "Mangle (Bear)", "Shred", "Ferocious Bite",
    -- Passive talents sit in the spellbook and collide like anything else.
    -- These two are why "Shr" and "Feroci" are not usable prefixes.
    "Shredding Attacks", "Ferocity",
    "Lacerate", "Maul", "Swipe (Bear)", "Swipe (Cat)", "Enrage",
    "Cat Form", "Dire Bear Form",
    "Moonfire", "Insect Swarm", "Wrath",
}

--[[ Stubbed API ---------------------------------------------------------- ]]

GetTime = function() return now end

BOOKTYPE_SPELL = "spell"
GetSpellName = function(i) return SPELLBOOK[i] end
local BY_ID = {
    [48566] = "Mangle (Cat)", [48572] = "Shred", [5217] = "Tiger's Fury",
    [52610] = "Savage Roar", [50334] = "Berserk",
    [48564] = "Mangle (Bear)", [48568] = "Lacerate", [48480] = "Maul",
    [48562] = "Swipe (Bear)", [62078] = "Swipe (Cat)",
    [768] = "Cat Form", [9634] = "Dire Bear Form", [5229] = "Enrage",
}

-- name, rank, icon, cost, isFunnel, powerType, castTime, minRange, maxRange
local MANA, RAGE, ENERGY = 0, 1, 3
local POWER_TYPE = setmetatable(
    {
        ["Moonfire"] = MANA, ["Insect Swarm"] = MANA, ["Wrath"] = MANA,
        -- Shapeshifting costs mana, which is what keeps Omen of Clarity from
        -- paying for a weave's entry and exit.
        ["Cat Form"] = MANA, ["Dire Bear Form"] = MANA,
        ["Mangle (Bear)"] = RAGE, ["Lacerate"] = RAGE, ["Maul"] = RAGE,
        ["Swipe (Bear)"] = RAGE, ["Enrage"] = RAGE,
    },
    { __index = function() return ENERGY end })
GetSpellInfo = function(name)
    if type(name) == "number" then
        local resolved = BY_ID[name]
        if not resolved then return nil end
        return resolved, nil, "icon", COST[resolved] or 0, nil, POWER_TYPE[resolved]
    end
    for _, s in ipairs(SPELLBOOK) do
        if s == name then return s, nil, "icon", COST[s] or 0, nil, POWER_TYPE[s] end
    end
    return nil
end

UnitClass = function() return "Druid", "DRUID" end
UnitExists = function(u) return u == "player" or u == "target" end
UnitHealth = function(u) return state.health[u] or 0 end
UnitHealthMax = function(u) return state.maxHealth[u] or 1 end
-- nil means "the unit's current power type", which for our cat druid is energy.
-- A pool the unit does not have reads 0, as it does on a live client -- that is
-- the behaviour [reserve] used to trip over.
UnitPower = function(_, t)
    if t == ENERGY or t == nil then return state.energy end
    if t == MANA then return state.mana end
    if t == RAGE then return state.rage end
    return 0
end
UnitPowerMax = function(_, t)
    if t == ENERGY or t == nil then return state.maxEnergy end
    if t == MANA then return state.maxMana end
    if t == RAGE then return state.maxRage end
    return 1
end
GetComboPoints = function() return state.cp end
GetUnitSpeed = function() return 0 end
GetActiveTalentGroup = function() return 1 end
GetNumRaidMembers = function() return 0 end
GetNumPartyMembers = function() return 0 end
UnitIsConnected = function() return true end
UnitIsDeadOrGhost = function() return false end
UnitIsVisible = function() return true end
UnitClassification = function() return "normal" end
UnitLevel = function() return 80 end
UnitCastingInfo = function() return nil end
UnitChannelInfo = function() return nil end
UnitThreatSituation = function() return 0 end
IsSpellInRange = function() return 1 end
GetTotemInfo = function() return false end
GetWeaponEnchantInfo = function() return false end
GetRuneCooldown = function() return 0, 0, true end
GetRuneType = function() return 1 end
GetItemCount = function() return 0 end
GetItemCooldown = function() return 0, 0 end
GetMacroBody = function() return nil end
GetMacroInfo = function() return nil end
GetMacroSpell = function() return nil end
SecureCmdOptionParse = function() return nil end
CastSpellByName = function() end
SetCVar, GetCVar, RegisterCVar = function() end, function() return "" end, function() end

UnitAura = function(unit, index, filter)
    local helpful = (filter == "HELPFUL")
    local matching = {}
    for name, a in pairs(state.auras[unit] or {}) do
        if a.helpful == helpful then matching[#matching + 1] = { name, a } end
    end
    table.sort(matching, function(x, y) return x[1] < y[1] end)
    local entry = matching[index]
    if not entry then return nil end
    local name, a = entry[1], entry[2]
    return name, nil, nil, a.stacks or 1, a.dispel, a.duration,
           a.remaining and (now + a.remaining) or 0,
           a.mine and "player" or "someone-else"
end

GetSpellCooldown = function(name)
    local remain = state.cooldowns[name]
    if not remain or remain <= 0 then return 0, 0 end
    return now, remain
end

-- Only the first return is consulted now; affordability is computed from
-- GetSpellInfo cost vs UnitPower. See TECHNICAL_DETAILS.md, "Open semantics".
IsUsableSpell = function() return true end

SlashCmdList = {}
CastSpellByID = function() end
GetActionInfo = function() end
HasAction = function() return false end
hooksecurefunc = function() end

CreateFrame = function()
    return {
        RegisterEvent = function() end,
        SetScript = function() end,
    }
end

DEFAULT_CHAT_FRAME = { AddMessage = function(_, m) print(m:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end }

--[[ Load the real source ------------------------------------------------- ]]

local SRC = "src/Interface/FrameXML/"
for _, file in ipairs({
    "MacroDSL_Core", "MacroDSL_Parser", "MacroDSL_Resolve",
    "MacroDSL_Conditions", "MacroDSL_Selectors", "MacroDSL_Exec",
    "MacroDSL_Display", "MacroDSL_Commands",
}) do
    local chunk, err = loadfile(SRC .. file .. ".lua")
    if not chunk then error("load " .. file .. ": " .. tostring(err)) end
    chunk()
end

local DSL = MacroDSL

--[[ Test scaffolding ----------------------------------------------------- ]]

local passed, failed = 0, 0

-- Every test starts from the same world. This restores the WHOLE of `state`,
-- not just the fields tests happen to set: anything left behind here becomes a
-- dependency on test order, which is silent and only surfaces when someone
-- reorders a block or adds one in the middle.
--
-- health and rage were the two that actually leaked. Nothing read health until
-- the burst lists arrived, at which point a target left at 40% by one case was
-- inherited by every case after it.
local function reset()
    state.energy, state.maxEnergy = 100, 100
    state.mana, state.maxMana = 10000, 10000
    state.rage, state.maxRage = 0, 100
    state.cp = 0
    state.health = { player = 100, target = 100 }
    state.maxHealth = { player = 100, target = 100 }
    state.auras = { player = {}, target = {} }
    state.cooldowns = {}
    DSL.FlushParseCache()
    DSL.FlushSpellCache()
end

local function buff(name, remaining, stacks)
    state.auras.player[name] = { helpful = true, mine = true,
        remaining = remaining or 30, stacks = stacks or 1, duration = 30 }
end

-- The name here is the AURA's name, which is not always the spell's. Both
-- Mangle (Cat) and Mangle (Bear) apply a debuff called plain "Mangle", so
-- that is what these tests stub. Getting this wrong is not cosmetic: the
-- harness stubbed "Mangle (Cat)" for a long time, and every macro in the docs
-- shipped with a Mangle clause that behaved differently in game than here.
local function debuff(name, remaining)
    state.auras.target[name] = { helpful = false, mine = true,
        remaining = remaining or 20, stacks = 1, duration = 20 }
end

local function check(label, body, wantSpell, wantStatus)
    local spell, _, status = DSL.Select(body, nil)
    local ok = (spell == wantSpell) and (status == (wantStatus or "cast"))
    if ok then
        passed = passed + 1
        print(string.format("  ok   %s", label))
    else
        failed = failed + 1
        print(string.format("  FAIL %s\n         want %s/%s  got %s/%s",
            label, tostring(wantSpell), tostring(wantStatus or "cast"),
            tostring(spell), tostring(status)))
    end
end

--[[ The feral cat priority list ----------------------------------------- ]]

-- Spelled out, because it fits. "Mangle" and "Savage" are both ambiguous as
-- *prefixes* -- Mangle (Cat) / Mangle (Bear), and Savage Roar / the Savage
-- Defense passive -- but the full names resolve exactly and are far easier to
-- read than an ID. "Tiger" stays a prefix; it is unique and is the feature
-- being demonstrated.
local FERAL =
    "[energy<40]Tiger;" ..
    "[cd:Tiger>15]Berserk;" ..
    "[cp>0,nobuff]Savage Roar;" ..
    "[buff:Clearcasting]Shred;" ..
    "[cp=5,nodebuff]Rip;" ..
    "[nodebuff]Rake;" ..
    "[nodebuff]Mangle (Cat);" ..
    "[reserve:Savage Roar/Rip/Rake/Mangle (Cat)]Shred"

print("\nferal priority list (" .. #("/cast " .. FERAL) .. " chars with /cast)")

reset()
state.energy = 20
buff("Savage Roar"); debuff("Rip"); debuff("Rake"); debuff("Mangle")
check("low energy, TF ready -> Tiger's Fury", FERAL, "Tiger's Fury")

reset()
state.energy = 80
state.cooldowns["Tiger's Fury"] = 20
buff("Savage Roar"); debuff("Rip"); debuff("Rake"); debuff("Mangle")
check("TF on long cooldown -> Berserk", FERAL, "Berserk")

reset()
state.energy = 80
state.cp = 2
state.cooldowns["Tiger's Fury"] = 5
state.cooldowns["Berserk"] = 60
check("combo points, no Savage Roar -> Savage Roar", FERAL, "Savage Roar")

reset()
state.energy = 80
state.cp = 2
state.cooldowns["Tiger's Fury"] = 5
state.cooldowns["Berserk"] = 60
buff("Savage Roar"); buff("Clearcasting")
check("Clearcasting proc -> Shred", FERAL, "Shred")

-- The proc pays for the cast, so the cost check has to know about it. Shred
-- lists at 60 energy here; on 10 energy this used to pool and waste the proc.
reset()
state.energy = 10
state.cp = 2
state.cooldowns["Tiger's Fury"] = 5
state.cooldowns["Berserk"] = 60
buff("Savage Roar"); debuff("Rip"); debuff("Rake"); debuff("Mangle")
buff("Clearcasting")
check("Clearcasting makes an unaffordable Shred castable", FERAL, "Shred")

-- ... and without the proc the same energy still pools, so the fix did not
-- simply switch pooling off. Rake is down here so a clause actually matches
-- and cannot be paid for, which is the state that pools; the reserve filler
-- above it fails its condition instead and would merely fall through.
reset()
state.energy = 10
state.cp = 2
state.cooldowns["Tiger's Fury"] = 5
state.cooldowns["Berserk"] = 60
buff("Savage Roar"); debuff("Rip"); debuff("Mangle")
check("no proc, same energy -> still pools", FERAL, nil, "pool")

-- The proc covers that Rake too, which is the same fix seen from the other
-- side: a matching clause that used to stall now fires.
reset()
state.energy = 10
state.cp = 2
state.cooldowns["Tiger's Fury"] = 5
state.cooldowns["Berserk"] = 60
buff("Savage Roar"); debuff("Rip"); debuff("Mangle")
buff("Clearcasting")
check("Clearcasting pays for a matching Rake", "[nodebuff]Rake", "Rake")

-- Omen of Clarity pays for offensive abilities, not for a shapeshift's mana.
-- A bear weave must not talk itself into a shift it cannot afford.
reset()
state.mana = 50
buff("Clearcasting")
check("Clearcasting does not pay a druid's mana costs",
    "Wrath", nil, "pool")

-- Same aura name, different proc: WotLK's Elemental Focus is 40% off, not
-- free, so a shaman on 200 mana still cannot pay for a 300 mana Wrath but a
-- mage on the same mana can.
reset()
buff("Clearcasting")
local realUnitClass = UnitClass
for class, want in pairs({ SHAMAN = 0.6, MAGE = 0, DRUID = 1, WARRIOR = 1 }) do
    UnitClass = function() return class, class end
    local got = DSL.CostMultiplier(DSL.POWER.mana)
    if got == want then
        passed = passed + 1
        print("  ok   " .. class .. " Clearcasting mana multiplier " .. got)
    else
        failed = failed + 1
        print("  FAIL " .. class .. " mana multiplier " .. tostring(got) ..
              ", want " .. want)
    end
end
UnitClass = realUnitClass

reset()
state.energy = 80
state.cp = 5
state.cooldowns["Tiger's Fury"] = 5
state.cooldowns["Berserk"] = 60
buff("Savage Roar")
check("5 combo points, no Rip -> Rip", FERAL, "Rip")

reset()
state.energy = 80
state.cp = 2
state.cooldowns["Tiger's Fury"] = 5
state.cooldowns["Berserk"] = 60
buff("Savage Roar"); debuff("Rip")
check("Rake missing -> Rake", FERAL, "Rake")

reset()
state.energy = 80
state.cp = 2
state.cooldowns["Tiger's Fury"] = 5
state.cooldowns["Berserk"] = 60
buff("Savage Roar"); debuff("Rip"); debuff("Rake")
check("Mangle missing -> Mangle (Cat)", FERAL, "Mangle (Cat)")

reset()
state.energy = 100
state.cp = 2
state.cooldowns["Tiger's Fury"] = 5
state.cooldowns["Berserk"] = 60
buff("Savage Roar", 20); debuff("Rip", 15); debuff("Rake", 8); debuff("Mangle", 10)
check("everything up, energy to spare -> Shred", FERAL, "Shred")

reset()
state.energy = 70
state.cp = 2
state.cooldowns["Tiger's Fury"] = 5
state.cooldowns["Berserk"] = 60
buff("Savage Roar", 4); debuff("Rip", 3); debuff("Rake", 1); debuff("Mangle", 2)
check("everything expiring at once -> hold energy", FERAL, nil, "none")

reset()
state.energy = 15
state.cp = 2
state.cooldowns["Tiger's Fury"] = 5
state.cooldowns["Berserk"] = 60
buff("Savage Roar"); debuff("Rip")
check("Rake due but unaffordable -> pool, not Shred", FERAL, nil, "pool")

--[[ Aura names are not spell names -------------------------------------- ]]

-- Mangle (Cat) and Mangle (Bear) both apply a debuff called plain "Mangle".
-- Every aura lookup therefore retries on the name with its trailing
-- parenthetical stripped, or [nodebuff]Mangle (Cat) reads as "always down"
-- and fires on every press while its bleed is sitting on the target.
print("\naura names vs spell names")

reset()
state.energy = 100
debuff("Mangle", 20)
check("[nodebuff]Mangle (Cat) sees the plain Mangle debuff",
    "[nodebuff]Mangle (Cat);Shred", "Shred")

reset()
state.energy = 100
debuff("Mangle", 20)
check("[debuff:Mangle (Cat)] reads its duration too",
    "[debuff:Mangle (Cat)>5s]Shred;Rake", "Shred")

reset()
state.energy = 100
debuff("Mangle", 2)
check("... and reads it correctly when it is nearly gone",
    "[debuff:Mangle (Cat)>5s]Shred;Rake", "Rake")

-- The bear form's Mangle satisfies the cat clause, which is the whole point
-- of the retry: a weave keeps the debuff up from either form.
reset()
state.energy = 100
debuff("Mangle", 20)
check("[nodebuff]Mangle (Bear) sees it as well",
    "[nodebuff]Mangle (Bear);Shred", "Shred")

-- The retry is a fallback, not a rewrite: an aura that really is named with a
-- suffix still matches exactly, and is not confused with a different aura
-- sharing its base name.
reset()
debuff("Faerie Fire (Feral)", 40)
debuff("Faerie Fire", 12)
local stacks, remain = DSL.FindAura("target", "Faerie Fire (Feral)", false, true)
if remain == 40 then
    passed = passed + 1
    print("  ok   an exactly-named suffixed aura wins over its base name")
else
    failed = failed + 1
    print("  FAIL suffixed aura: got remain " .. tostring(remain) .. ", want 40")
end

reset()
if DSL.FindAura("target", "Mangle (Cat)", false, true) == nil then
    passed = passed + 1
    print("  ok   absent either way is still absent")
else
    failed = failed + 1
    print("  FAIL Mangle (Cat) found an aura that is not there")
end

--[[ [reserve] regressions ------------------------------------------------ ]]

-- Both halves of the bug that made the feral list dead-end at full energy.
print("\nreserve regressions")

-- 1. A listed ability whose aura cannot be found is dropped from the plan,
--    not charged as due now. Charged, one unfindable name silently held the
--    filler back at every energy level.
reset()
state.energy = 70   -- Shred 60, and Rip's 30 would not fit on top of it
check("an absent aura is not a bill", "[reserve:Rip]Shred", "Shred")

-- 2. ... but a present one still is, so this did not just switch reserving
--    off. Mangle is the name that used to go unfound.
reset()
state.energy = 100  -- 100 - 60 = 40, one energy short of Mangle's 45
debuff("Mangle", 0)
check("a Mangle due right now is still reserved for",
    "[reserve:Mangle (Cat)]Shred", nil, "none")

reset()
state.energy = 100  -- five seconds of regen covers it
debuff("Mangle", 5)
check("... and is affordable once there is time to regenerate",
    "[reserve:Mangle (Cat)]Shred", "Shred")

reset()
state.energy = 100
debuff("Mangle", 0)
check("naming it by spell ID behaves identically",
    "[reserve:48566]Shred", nil, "none")

-- 3. The deadlock the two bugs made together, on the shipped list: with Rip
--    down and unreachable (Rip needs 5 combo points), Shred + Rip + Mangle
--    could not fit under the energy cap at ANY energy, so the filler never
--    fired, no combo points accrued, Rip never came back up, and the button
--    did nothing but refresh Rake as it wore off.
reset()
state.energy = 100
state.cp = 2
state.cooldowns["Tiger's Fury"] = 5
state.cooldowns["Berserk"] = 60
buff("Savage Roar", 20); debuff("Rake", 8); debuff("Mangle", 20)
check("Rip down at full energy -> Shred, not a dead button", FERAL, "Shred")

--[[ Core semantics ------------------------------------------------------ ]]

print("\nsemantics")

reset()
state.cooldowns["Rake"] = 10
debuff("Rip")
check("cooldown skip falls through", "[nodebuff]Rake;[nodebuff]Rip;Shred", "Shred")

reset()
state.cooldowns["Rake"] = 10
check("[force] defeats the cooldown skip", "[force,nodebuff]Rake;Shred", "Rake")

reset()
state.energy = 10
check("unaffordable pools by default", "[nodebuff]Rake;Shred", nil, "pool")

reset()
state.energy = 10
check("[nopool] falls through instead", "[nopool,nodebuff]Rake;[nopool]Shred", nil, "none")

reset()
state.energy = 50
check("bare fallback clause always matches", "[cp>4]Rip;Rake", "Rake")

-- Note the asymmetry, which is the point: "Savage" is an ambiguous *spell*
-- prefix (Savage Roar / Savage Defense) so the cast target must be an ID, but
-- it is a fine *aura* prefix, because aura names are matched against the auras
-- actually present and only Savage Roar is up.
reset()
buff("Savage Roar", 2)
check("aura seconds comparison", "[buff:Savage<3s]52610;Shred", "Savage Roar")

reset()
buff("Savage Roar", 20)
check("aura seconds comparison, not yet", "[buff:Savage<3s]52610;Shred", "Shred")

reset()
state.energy = 100
debuff("Rake"); state.auras.target["Rake"].mine = false
check("another player's debuff is not yours", "[nodebuff]Rake;Shred", "Rake")

reset()
state.energy = 100
debuff("Rake"); state.auras.target["Rake"].mine = false
check("anydebuff accepts any caster", "[noanydebuff]Rake;Shred", "Shred")

reset()
state.energy = 100
check("lua escape hatch", "[lua:UnitPower('player', 3) > 50]Shred;Rake", "Shred")

reset()
state.energy = 50   -- below the lua threshold but still enough for Rake
check("lua escape hatch, false branch", "[lua:UnitPower('player', 3) > 50]Shred;Rake", "Rake")

reset()
state.energy = 100
check("multiple groups are OR'd", "[cp>4][energy>50]Shred;Rake", "Shred")

reset()
check("spell ID reference", "[nodebuff:48566]48566", "Mangle (Cat)")

--[[ [reserve] on pools other than energy -------------------------------- ]]

-- Costs: Wrath 300, Moonfire 500, Insect Swarm 400.
print("\nreserve, non-energy pools")

local MOONKIN = "[reserve:Moonfire/Insect Swarm]Wrath"

-- Both DoTs are up in these three: a listed ability whose aura is absent is
-- dropped from the plan, not charged (see "an absent aura is not a bill" in
-- the reserve regressions below).
reset()
state.mana = 10000
debuff("Moonfire", 6); debuff("Insect Swarm", 8)
check("mana filler with mana to spare", MOONKIN, "Wrath")

reset()
state.mana = 1300   -- 300 + 500 + 400, exactly
debuff("Moonfire", 6); debuff("Insect Swarm", 8)
check("mana filler with the budget exactly covered", MOONKIN, "Wrath")

reset()
state.mana = 1000   -- short by 200 once both DoTs are paid for
debuff("Moonfire", 6); debuff("Insect Swarm", 8)
check("mana filler short of the budget holds", MOONKIN, nil, "none")

reset()
state.mana = 1000
debuff("Moonfire", 18); debuff("Insect Swarm", 20)
check("no regen credited for mana, however distant the expiries",
    MOONKIN, nil, "none")

reset()
state.energy = 100  -- Shred costs 60; Moonfire's 500 mana must not be charged
check("a mana ability in an energy list is skipped, not charged",
    "[reserve:Moonfire]Shred", "Shred")

reset()
state.energy = 30   -- and the energy side of a mixed list still counts
check("the energy half of a mixed list is still paid for",
    "[reserve:Moonfire/Rake]Shred", nil, "none")

--[[ The cat page of a weaving rotation ---------------------------------- ]]

-- The single-target list with the weave entry appended, exactly as
-- docs/examples.md ships it. The entry sits below the filler: shifting is
-- what replaces pooling, so it only fires when there is no cat cast worth
-- making.
local WEAVE_CAT = FERAL ..
    ";[energy<40,debuff:Rip>4s,nobuff:Berserk]Dire Bear Form"

print("\ncat weave page (" .. #("/mc " .. WEAVE_CAT) .. " chars with /mc)")

local function weaving()
    state.cp = 2
    state.cooldowns["Tiger's Fury"] = 5
    state.cooldowns["Berserk"] = 60
    buff("Savage Roar", 20); debuff("Rip", 20)
    debuff("Rake", 8); debuff("Mangle", 20)
end

reset()
state.energy = 35
weaving()
check("nothing left to cast in cat -> shift to bear", WEAVE_CAT, "Dire Bear Form")

reset()
state.energy = 100
weaving()
check("energy to spare -> stay in cat and Shred", WEAVE_CAT, "Shred")

-- Do not leave cat with a Rip about to fall off: it cannot be reapplied from
-- bear, and re-Ripping costs a fresh five combo points.
reset()
state.energy = 35
weaving(); debuff("Rip", 2)
check("Rip about to drop -> hold, do not shift", WEAVE_CAT, nil, "none")

reset()
state.energy = 35
weaving(); buff("Berserk", 10)
check("Berserk running -> hold, do not shift", WEAVE_CAT, nil, "none")

-- The regression that started all this, on the shipped macro: at full energy
-- with Rip down, this list did nothing at all until Rake wore off.
reset()
state.energy = 100
weaving()
state.auras.target["Rip"] = nil
check("Rip down at full energy -> Shred, not a dead button", WEAVE_CAT, "Shred")

--[[ The bear page of a weaving rotation --------------------------------- ]]

-- No form conditions in here at all: the Cat and Bear action bar pages are
-- swapped by the game, so this list only ever runs in Dire Bear Form and the
-- engine's own "unusable in this form" skip covers the rest.
local BEAR =
    "[energy>70][debuff:Rip<3s][buff:Clearcasting]Cat Form;" ..
    "[nopool]Enrage;" ..
    "[nopool]Mangle (Bear);" ..
    "[nopool]Lacerate;" ..
    "[nopool]Maul;" ..
    "Cat Form"

print("\nbear weave page (" .. #("/mc " .. BEAR) .. " chars with /mc)")

reset()
state.energy = 30; state.rage = 60
state.cooldowns["Enrage"] = 60
debuff("Rip", 20)
check("rage to spend -> Mangle (Bear)", BEAR, "Mangle (Bear)")

reset()
state.energy = 30; state.rage = 60
state.cooldowns["Enrage"] = 60
state.cooldowns["Mangle (Bear)"] = 4
debuff("Rip", 20)
check("Mangle on cooldown -> Lacerate", BEAR, "Lacerate")

-- The reason every rage clause carries [nopool]. At 10 rage Mangle (Bear)
-- matches and cannot be paid for; pooling there would strand you in bear
-- pressing a button that does nothing, so it must fall through instead.
reset()
state.energy = 30; state.rage = 10
state.cooldowns["Enrage"] = 60
debuff("Rip", 20)
check("rage starved -> falls through to Maul, never pools", BEAR, "Maul")

reset()
state.energy = 30; state.rage = 5
state.cooldowns["Enrage"] = 60
debuff("Rip", 20)
check("under every rage cost -> shift back to cat", BEAR, "Cat Form")

-- Enrage outranks Mangle: it is free, and its 20 rage is what pays for the
-- Mangle on the following press.
reset()
state.energy = 30; state.rage = 10
debuff("Rip", 20)
check("Enrage available -> Enrage", BEAR, "Enrage")

reset()
state.energy = 80; state.rage = 60
debuff("Rip", 20)
check("energy nearly capped -> shift back to cat", BEAR, "Cat Form")

reset()
state.energy = 30; state.rage = 60
debuff("Rip", 2)
check("Rip about to drop -> shift back to cat", BEAR, "Cat Form")

reset()
state.energy = 30; state.rage = 60
debuff("Rip", 20); buff("Clearcasting")
check("Clearcasting -> shift back and spend it in cat", BEAR, "Cat Form")

-- Omen of Clarity does not pay for a shapeshift, so a weave cannot exit into
-- a Cat Form it has no mana for.
reset()
state.energy = 80; state.rage = 0; state.mana = 50
debuff("Rip", 20)
check("no mana for the shift -> pools rather than lying", BEAR, nil, "pool")

reset()
print("\nresolution")
for _, prefix in ipairs({ "Mangle", "Savage" }) do
    local name, reason = DSL.ResolveVerbose(prefix)
    if name then
        failed = failed + 1
        print("  FAIL '" .. prefix .. "' should not resolve, got " .. tostring(name))
    else
        passed = passed + 1
        print("  ok   ambiguous prefix rejected: " .. tostring(reason))
    end
end

-- The IDs a cramped feral macro reaches for when it runs out of characters.
-- The doc macros spell both of these out now, but [reserve] and the aura
-- conditions still have to accept an ID and land on the same spell.
for id, want in pairs({ [52610] = "Savage Roar", [48566] = "Mangle (Cat)" }) do
    local got = DSL.Resolve(tostring(id))
    if got == want then
        passed = passed + 1
        print("  ok   " .. id .. " -> " .. want)
    else
        failed = failed + 1
        print("  FAIL " .. id .. " -> " .. tostring(got) .. ", want " .. want)
    end
end

local exact = DSL.ResolveVerbose("Shred")
if exact == "Shred" then
    passed = passed + 1
    print("  ok   exact name resolves")
else
    failed = failed + 1
    print("  FAIL exact name: got " .. tostring(exact))
end

--[[ Feral burst, short fights ------------------------------------------- ]]

-- The lists in examples.md under "Feral burst, short fights". They swap the
-- finisher priority to Ferocious Bite and gate everything on how much target
-- is left, for fights that end before Rip would tick out.
--
-- Ferocious Bite is the reason these need their own cost entry: it spends 35
-- and then converts up to 30 MORE energy into damage, in a step separate from
-- paying the cost. A Clearcasting proc waives the cost but not the conversion,
-- which is why the proc clause waits for 30 energy rather than firing at 0.
local BURST_MANGLE =
    "[energy<40]Tiger;" ..
    "[cp>0,cp<3,nobuff,hp>50]Savage Roar;" ..
    "[cp=5,debuff<3s,hp>60]Rip;" ..
    "[cp>=3,hp<20][cp=5,hp<35][cp=5,buff:Clearcast,energy>=30][cp=5,energy>=65]Ferocious Bite;" ..
    "[cp<5,nodebuff,hp>25]Rake;" ..
    "[cp<5]Mangle (Cat)"

local BURST_SHRED =
    "[energy<40]Tiger;" ..
    "[cp>0,cp<3,nobuff,hp>50]Savage Roar;" ..
    "[cp<5,buff:Clearc]Shred;" ..
    "[cp=5,debuff<3s,hp>60]Rip;" ..
    "[cp>2,hp<20][cp=5,hp<35][cp=5,buff:Clearc,energy>29][cp=5,energy>64]Ferocio;" ..
    "[cp<5,nodebuff,hp>25]Rake;" ..
    "[cp<5,nodebuff]Mangle (Cat);" ..
    "[cp<5]Shred"

print("\nburst, no Shred (" .. #("/mcast " .. BURST_MANGLE) .. " chars with /mcast)")

-- Rake and Savage Roar up, so the list is past its opening moves.
local function burst()
    reset(); debuff("Rake"); buff("Savage Roar")
end

burst(); state.cp = 5; state.energy = 100
check("5 cp, full-health target -> Rip", BURST_MANGLE, "Rip")

burst(); state.cp = 5; debuff("Rip", 2); state.energy = 100
check("Rip about to drop -> refresh it", BURST_MANGLE, "Rip")

burst(); state.cp = 5; debuff("Rip", 12); state.energy = 70; state.health.target = 50
check("target under 60% -> Bite, not Rip", BURST_MANGLE, "Ferocious Bite")

burst(); state.cp = 5; debuff("Rip", 12); state.energy = 45
check("5 cp, 45 energy -> pool for the Bite bonus", BURST_MANGLE, nil, "none")

burst(); state.cp = 5; debuff("Rip", 12); state.energy = 45; buff("Clearcasting")
check("... but a proc pays the cost, so 45 is already full value",
    BURST_MANGLE, "Ferocious Bite")

burst(); state.cp = 5; debuff("Rip", 12); state.energy = 20; buff("Clearcasting")
state.cooldowns["Tiger's Fury"] = 20
check("a proc under 30 energy still waits for the conversion",
    BURST_MANGLE, nil, "none")

burst(); state.cp = 5; debuff("Rip", 12); state.energy = 40; state.health.target = 30
check("target under 35% -> Bite now, no pooling", BURST_MANGLE, "Ferocious Bite")

burst(); state.cp = 3; state.energy = 40; state.health.target = 15
check("3 cp under 20% -> dump the Bite early", BURST_MANGLE, "Ferocious Bite")

burst(); state.cp = 3; state.energy = 100; state.health.target = 30
check("3 cp at 30% -> still worth building", BURST_MANGLE, "Mangle (Cat)")

burst(); state.cp = 0; state.energy = 100; state.health.target = 20
state.auras.target["Rake"] = nil
check("no fresh Rake on a target under 25%", BURST_MANGLE, "Mangle (Cat)")

burst(); state.auras.player = {}; state.cp = 1; state.energy = 100
state.health.target = 40
check("Savage Roar is gated off a half-dead target", BURST_MANGLE, "Mangle (Cat)")

burst(); state.auras.player = {}; state.cp = 1; state.energy = 100
check("... and goes up on a healthy one", BURST_MANGLE, "Savage Roar")

print("\nburst, with Shred (" .. #("/mc " .. BURST_SHRED) .. " chars with /mc)")

burst(); debuff("Mangle"); state.cp = 2; state.energy = 100
check("everything up -> Shred is the filler", BURST_SHRED, "Shred")

burst(); debuff("Mangle"); state.cp = 2; state.energy = 50
check("Shred unaffordable -> pool, do not drop to Mangle", BURST_SHRED, nil, "pool")

burst(); debuff("Mangle"); state.cp = 2; state.energy = 10; buff("Clearcasting")
state.cooldowns["Tiger's Fury"] = 20
check("a proc goes to Shred, the 60-energy save", BURST_SHRED, "Shred")

burst(); buff("Clearcasting"); state.cp = 2; state.energy = 10
state.cooldowns["Tiger's Fury"] = 20
check("... and outranks a missing Mangle", BURST_SHRED, "Shred")

burst(); debuff("Mangle"); state.cp = 5; state.energy = 100
check("5 cp still goes to Rip first", BURST_SHRED, "Rip")

burst(); state.cp = 2; state.energy = 100
check("Mangle is upkeep here, not filler", BURST_SHRED, "Mangle (Cat)")

--[[ Prefix safety -------------------------------------------------------- ]]

-- Every shortened name in the burst lists, plus the two that look reasonable
-- and silently resolve to nothing. See language.md, "Naming spells".
print("\nprefix safety")

local function resolves(text, want, label)
    local got = DSL.ResolveVerbose(text)
    if got == want then
        passed = passed + 1
        print(string.format("  ok   %s", label))
    else
        failed = failed + 1
        print(string.format("  FAIL %s\n         want %s  got %s",
            label, tostring(want), tostring(got)))
    end
end

resolves("Shr", nil, "'Shr' is ambiguous: Shred / Shredding Attacks")
resolves("Shred", "Shred", "'Shred' is an exact name and wins outright")
resolves("Feroci", nil, "'Feroci' is ambiguous: Ferocious Bite / Ferocity")
resolves("Ferocio", "Ferocious Bite", "'Ferocio' clears Ferocity")
resolves("Savage R", "Savage Roar", "'Savage R' clears Savage Defense")

-- Truncating into a parenthetical resolves fine as a SPELL...
resolves("Mangle (C", "Mangle (Cat)", "'Mangle (C' resolves as a spell")

-- ...but the aura retry strips a trailing parenthetical with %b(), which needs
-- balanced parens, so the clause stops seeing the plain "Mangle" debuff.
reset(); debuff("Mangle")
check("[nodebuff]Mangle (Cat) sees the plain Mangle debuff",
    "[nodebuff]Mangle (Cat);Shred", "Shred")

-- And the damage is not confined to that clause: SplitTopLevel counts "(" as
-- depth, so one unclosed paren means no later ";" separates anything and the
-- rest of the macro is absorbed as spell text. The button goes dead.
reset(); debuff("Mangle")
local swallowed = DSL.Parse("[nodebuff]Mangle (C;Shred")
if #swallowed == 1 and swallowed[1].spell == "Mangle (C;Shred" then
    passed = passed + 1
    print("  ok   an unclosed '(' swallows every later clause")
else
    failed = failed + 1
    print("  FAIL unclosed '(': got " .. #swallowed .. " clauses, spell " ..
        tostring(swallowed[1] and swallowed[1].spell))
end

reset(); debuff("Mangle")
check("... leaving a dead button, not a fallback to Shred",
    "[nodebuff]Mangle (C;Shred", nil, "none")


--[[ The harness itself -------------------------------------------------- ]]

-- Tests must be independent and idempotent: each one starts from the same
-- world regardless of what ran before it. That holds only if reset() puts
-- every field back, so dirty all of them and check.
print("\nharness")

state.energy, state.maxEnergy = 7, 7
state.mana, state.maxMana = 1, 1
state.rage, state.maxRage = 99, 99
state.cp = 4
state.health = { player = 11, target = 22 }
state.maxHealth = { player = 33, target = 44 }
state.auras = { player = { Junk = {} }, target = { Junk = {} } }
state.cooldowns = { Junk = 60 }
reset()

local clean, why = DeepEqual(PRISTINE, state)
if clean then
    passed = passed + 1
    print("  ok   reset() restores every field of state")
else
    failed = failed + 1
    print("  FAIL reset() leaks state -- " .. tostring(why))
end

-- Same list, run twice from a reset, must decide the same way. Catches a test
-- that mutates the world through DSL rather than through `state`.
reset(); debuff("Rake"); buff("Savage Roar"); state.cp = 5
local first = DSL.Select(BURST_MANGLE, nil)
reset(); debuff("Rake"); buff("Savage Roar"); state.cp = 5
local second = DSL.Select(BURST_MANGLE, nil)
if first == second and first == "Rip" then
    passed = passed + 1
    print("  ok   the same world decides the same way twice")
else
    failed = failed + 1
    print("  FAIL not idempotent: " .. tostring(first) .. " then " .. tostring(second))
end

print(string.format("\n%d passed, %d failed\n", passed, failed))
if failed > 0 then os.exit(1) end

--[[---------------------------------------------------------------------------
    MacroDSL — unit selectors

    Extends stock @unit with selectors that pick a unit by predicate:

        @lowest            lowest-health group member
        @lowest:party      restricted to the party even while in a raid
        @dispel:magic      first group member with a dispellable Magic debuff

    This is the capability an addon cannot have. Choosing a target from game
    state and then casting on it is exactly what taint blocks; here it is
    ordinary code.

    Anything not registered below is passed through untouched, so @focus,
    @mouseover, @party1 and friends behave exactly as they always did.
-----------------------------------------------------------------------------]]

if MACRODSL_SHADOWED then return end

local DSL = MacroDSL

-- Every unit we can sensibly heal or dispel, player included.
local function GroupUnits(scope)
    local units = {}
    local raid = GetNumRaidMembers() or 0
    if raid > 0 and scope ~= "party" then
        for i = 1, raid do units[#units + 1] = "raid" .. i end
    else
        units[1] = "player"
        for i = 1, (GetNumPartyMembers() or 0) do units[#units + 1] = "party" .. i end
    end
    return units
end

local function IsViable(unit)
    return UnitExists(unit)
       and UnitIsConnected(unit)
       and not UnitIsDeadOrGhost(unit)
       and UnitIsVisible(unit)
end

DSL.selectors.lowest = function(scope)
    local best, bestPct
    for _, unit in ipairs(GroupUnits(scope)) do
        if IsViable(unit) then
            local pct = UnitHealth(unit) / math.max(UnitHealthMax(unit), 1)
            if not bestPct or pct < bestPct then best, bestPct = unit, pct end
        end
    end
    return best
end

-- @dispel:magic|curse|disease|poison — omit the type to accept any.
DSL.selectors.dispel = function(kind)
    local want = kind and kind:lower()
    for _, unit in ipairs(GroupUnits()) do
        if IsViable(unit) then
            for i = 1, 40 do
                local name, _, _, _, dispelType = UnitAura(unit, i, "HARMFUL")
                if not name then break end
                if dispelType and (not want or dispelType:lower() == want) then
                    return unit
                end
            end
        end
    end
    return nil
end

-- Resolve a parsed selector to a unit ID. Unknown names pass through as
-- literal unit tokens.
function DSL.ResolveSelector(name, arg)
    local handler = DSL.selectors[(name or ""):lower()]
    if handler then return handler(arg) end
    return name
end

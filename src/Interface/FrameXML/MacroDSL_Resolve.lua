--[[---------------------------------------------------------------------------
    MacroDSL — spell name resolution

    Resolution order for any spell reference written in a macro:

        1. numeric        -> GetSpellInfo(spellID)      locale-proof, exact
        2. exact name     -> matched against the player's spellbook
        3. unique prefix  -> "Tiger" resolves "Tiger's Fury"

    There is deliberately no alias table. Spell IDs already cover every case an
    alias would, without a second naming scheme to learn, persist and keep in
    sync — and prefix matching covers readability, matching against the
    player's own localized spellbook so it works on every locale for free.

    Deliberately absent: edit-distance fuzzy matching. It is the one strategy
    that fails silently and in the worst possible place — mid-fight, having
    picked a spell you did not mean. "Mangle" resolving to Mangle (Bear)
    instead of Mangle (Cat) is a wipe, not a typo. An ambiguous prefix is a
    hard error here, reported at authoring time.

    Resolution results are cached and the cache is dropped whenever the
    spellbook changes (learning a spell, switching talent specs).
-----------------------------------------------------------------------------]]

if MACRODSL_SHADOWED then return end

local DSL = MacroDSL

local cache = {}       -- lowercase input -> resolved name, or false when unresolvable
local spellbook = nil  -- lowercase name  -> canonical name

function DSL.FlushSpellCache()
    cache = {}
    spellbook = nil
end

-- Build a lowercase index of every spell the player knows.
local function BuildSpellbook()
    spellbook = {}
    local i = 1
    while true do
        local name = GetSpellName(i, BOOKTYPE_SPELL)
        if not name then break end
        spellbook[name:lower()] = name
        i = i + 1
    end
    return spellbook
end

-- Returns canonicalName, or nil plus a reason string.
local function ResolveUncached(text)
    local key = text:lower()

    -- 1. Spell ID.
    local id = tonumber(text)
    if id then
        local name = GetSpellInfo(id)
        if name then return name end
        return nil, "unknown spell ID " .. text
    end

    local book = spellbook or BuildSpellbook()

    -- 2. Exact name.
    if book[key] then return book[key] end

    -- 3. Unique prefix. Collect every match rather than bailing at the second:
    -- an ambiguity report is only useful if it names what to disambiguate to.
    local matches = {}
    for lower, canonical in pairs(book) do
        if lower:sub(1, #key) == key then
            matches[#matches + 1] = canonical
        end
    end
    if #matches == 1 then return matches[1] end
    if #matches > 1 then
        table.sort(matches)
        local shown = matches
        if #matches > 6 then
            shown = { unpack(matches, 1, 6) }
            shown[7] = "... and " .. (#matches - 6) .. " more"
        end
        return nil, "'" .. text .. "' is ambiguous: " .. table.concat(shown, ", ")
    end

    -- Not in the spellbook. Fall through to the raw text: it may be an item,
    -- a pet ability, or a spell the client knows about but the book does not.
    if GetSpellInfo(text) then return text end
    return nil, "no spell matching '" .. text .. "'"
end

-- Resolve a spell reference. Never throws; returns nil on failure.
function DSL.Resolve(text)
    if not text or text == "" then return nil end
    local key = text:lower()

    local hit = cache[key]
    if hit ~= nil then
        if hit == false then return nil end
        return hit
    end

    local name, reason = ResolveUncached(text)
    cache[key] = name or false
    if not name then DSL.Debug("resolve failed: " .. tostring(reason)) end
    return name, reason
end

--[[ Aura names -----------------------------------------------------------

    Aura conditions cannot go through DSL.Resolve alone: the auras a rotation
    cares about are frequently not spells the player knows. Clearcasting,
    Fingers of Frost and Hot Streak are procs with no spellbook entry, so
    spellbook matching finds nothing.

    A numeric reference still resolves through GetSpellInfo, which is how you
    name a proc aura unambiguously. Anything else is taken as written and
    matched against the auras actually present, exact-then-prefix, by
    DSL.FindAura.
--------------------------------------------------------------------------]]

function DSL.ResolveAuraName(text)
    if not text or text == "" then return nil end
    local id = tonumber(text)
    if id then return (GetSpellInfo(id)) or text end
    return DSL.Resolve(text) or text
end

-- Resolve and report. Used by /mdsl check so ambiguity surfaces while the
-- player is editing rather than as a dead button in a raid.
function DSL.ResolveVerbose(text)
    local key = text:lower()
    cache[key] = nil
    return ResolveUncached(text)
end

local watcher = CreateFrame("Frame")
watcher:RegisterEvent("SPELLS_CHANGED")
watcher:RegisterEvent("LEARNED_SPELL_IN_TAB")
watcher:RegisterEvent("PLAYER_TALENT_UPDATE")
watcher:SetScript("OnEvent", function() DSL.FlushSpellCache() end)

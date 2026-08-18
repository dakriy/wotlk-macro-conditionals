--[[---------------------------------------------------------------------------
    MacroDSL — evaluation and execution

    Two behaviours make a priority list behave the way people expect, and both
    are on by default:

    COOLDOWN SKIP
        A clause whose conditions pass but whose spell is on cooldown falls
        through to the next clause. This is what "priority list" already means,
        and it deletes a [ready:X] token from nearly every line.
        Opt out per clause with [force].

    POOLING
        A clause whose conditions pass but whose spell is unaffordable stops
        evaluation and casts nothing, rather than falling through. This is what
        "pool energy first if needed" means: the button does nothing, the
        player keeps pressing, and the press where the resource crosses the
        threshold fires the ability.

        Falling through instead would be wrong — a feral short on energy for
        Rake must wait for Rake, not spend the energy on Shred.
        Opt out per clause with [nopool].

    Everything here is wrapped so that a bug degrades to stock behaviour
    instead of a dead action bar.
-----------------------------------------------------------------------------]]

if MACRODSL_SHADOWED then return end

local DSL = MacroDSL

--[[ Evaluation ----------------------------------------------------------- ]]

-- Evaluate one bracket group. Returns pass, explicitUnit.
--
-- explicitUnit is nil unless the group named one with @unit. That distinction
-- matters at cast time: Blizzard passes the target through only when the macro
-- asked for it (ChatFrame.lua:1030 `local action, target = SecureCmdOptionParse`),
-- and always forcing "target" is not the same thing. Conditions still read
-- "target" as their default unit.
local function EvalGroup(group, spellText, trace)
    local explicitUnit = nil

    -- Selectors first: they set the unit that the rest of the group sees.
    for _, cond in ipairs(group) do
        if cond.selector then
            local resolved = DSL.ResolveSelector(cond.selector, cond.selectorArg)
            if not resolved then return false, nil end
            explicitUnit = resolved
        end
    end

    local ctx = { unit = explicitUnit or "target", spell = spellText }
    ctx.spellName = DSL.Resolve(spellText)

    for _, cond in ipairs(group) do
        if not cond.selector then
            local handler = DSL.conditions[cond.name]
            local result
            DSL.lastActual = nil
            if handler then
                local ok, value = pcall(handler, ctx, cond)
                result = ok and value and true or false
                if not ok and trace then
                    trace[#trace + 1] = "  ! " .. cond.name .. " errored: " .. tostring(value)
                end
                if cond.negated then result = not result end
            else
                -- Not ours: hand the token to Blizzard's own parser so every
                -- stock condition keeps working without being reimplemented.
                -- EvalStock applies negation itself.
                result = DSL.EvalStock(cond)
            end
            if trace then
                local actual = ""
                if cond.op and DSL.lastActual ~= nil then
                    local v = DSL.lastActual
                    if type(v) == "number" then v = string.format("%.4g", v) end
                    actual = " |cff999999(is " .. tostring(v) .. ")|r"
                end
                trace[#trace + 1] = string.format("  %s %s%s",
                    result and "|cff44ff44pass|r" or "|cffff4444fail|r",
                    (cond.negated and "no" or "") .. tostring(cond.name)
                        .. (cond.arg and (":" .. cond.arg) or "")
                        .. (cond.op and (cond.op .. tostring(cond.rawValue or "")) or ""),
                    actual)
            end
            if not result then return false, nil end
        end
    end

    return true, explicitUnit
end

-- Delegate an unrecognised condition to Blizzard's parser. Doing this rather
-- than reimplementing mod:, stance:, harm, help, combat, equipped: and the
-- rest keeps them exactly correct and keeps this project small.
function DSL.EvalStock(cond)
    if not SecureCmdOptionParse then return false end
    -- The parser only strips a leading "no" when the remainder is a condition
    -- we own, so a stock token still carries its own negation in cond.name.
    local text = tostring(cond.name)
    if cond.arg then text = text .. ":" .. cond.arg end
    local ok, result = pcall(SecureCmdOptionParse, "[" .. text .. "]MDSL")
    local passed = (ok and result == "MDSL") and true or false
    if cond.negated then passed = not passed end
    return passed
end

--[[ Selection ------------------------------------------------------------

    Returns spellName, unit, status
        status "cast" — cast spellName on unit
               "pool" — deliberately do nothing this press
               "none" — no clause matched
--------------------------------------------------------------------------]]

function DSL.Select(body, trace)
    for index, clause in ipairs(DSL.Parse(body)) do
        if trace then
            trace[#trace + 1] = string.format("|cffffcc00clause %d:|r %s", index, clause.spell)
        end

        local passed, unit = false, nil
        if #clause.groups == 0 then
            passed = (clause.spell ~= "")
        else
            for _, group in ipairs(clause.groups) do
                local ok, groupUnit = EvalGroup(group, clause.spell, trace)
                if ok then
                    passed, unit = true, groupUnit
                    break
                end
            end
        end

        if passed then
            local name = DSL.Resolve(clause.spell)
            if not name then
                if trace then trace[#trace + 1] = "  -> unresolved spell, skipping" end
            elseif (not clause.flags.force) and DSL.CooldownRemaining(name) > 0 then
                if trace then trace[#trace + 1] = "  -> on cooldown, skipping" end
            elseif not DSL.CanAfford(name) then
                if clause.flags.nopool then
                    if trace then trace[#trace + 1] = "  -> unaffordable, skipping (nopool)" end
                else
                    if trace then trace[#trace + 1] = "  -> |cff66ccffpooling|r for " .. name end
                    return nil, nil, "pool"
                end
            else
                -- IsUsableSpell's first return (wrong form, no target, ...) is
                -- still worth honouring where it exists; only its power flag is
                -- unverified, and affordability is handled above.
                local usable = true
                if IsUsableSpell then usable = IsUsableSpell(name) and true or false end
                if not usable then
                    if trace then trace[#trace + 1] = "  -> not usable, skipping" end
                else
                    if trace then trace[#trace + 1] = "  -> |cff44ff44cast|r " .. name end
                    return name, unit, "cast"
                end
            end
        end
    end
    return nil, nil, "none"
end

--[[ Casting -------------------------------------------------------------- ]]

-- CastSpellByName's second argument is a UNIT TOKEN, verified against the
-- client: ChatFrame.lua:1036 `CastSpellByName(action, target)` and
-- SecureTemplates.lua:339 `CastSpellByName(spell, unit)`.
function DSL.Cast(name, unit)
    -- unit is nil unless the macro named one; that matches what Blizzard's own
    -- /cast passes and lets the client apply its normal targeting rules.
    if type(name) == "number" and CastSpellByID then
        CastSpellByID(name, unit)
    else
        CastSpellByName(name, unit)
    end
end

--[[ Entry point --------------------------------------------------------

    DSL.Handle is called from SecureCmdList["MCAST"], which lives inside
    ChatFrame.lua (see tools/prepare-framexml.py).

    It MUST be dispatched from SecureCmdList and not the global SlashCmdList.
    SecureCmdList is a file-local that addons cannot write to; SlashCmdList is
    a global that every addon registers into, so merely iterating it to find a
    command taints the execution path and CastSpellByName is refused. That is
    not theoretical — it is what the first working build did, and it failed
    with "AddOn ACP attempted to call a forbidden function CastSpellByName
    from a tainted execution path".

    Both typed chat and action-bar macros arrive here: the C macro executor
    fires EXECUTE_CHAT_LINE per line into the hidden MacroEditBox
    (ChatFrame.lua:2466) -> ChatEdit_SendText -> ChatEdit_ParseText, which
    checks hash_SecureCmdList before any insecure dispatch.
--------------------------------------------------------------------------]]

local lastActionAt = 0
local safeMode = false

function DSL.Handle(msg)
    if safeMode or not msg or msg == "" then return end

    if DSL.addonMode then
        DSL.Print("addon mode — cannot cast. Use /mdsl explain.")
        return
    end

    -- GetTime() is constant within a frame and every line of a macro executes
    -- in one frame, so this collapses a multi-line macro to a single action.
    if lastActionAt == GetTime() then return end

    local ok, name, unit, status = pcall(DSL.Select, msg, nil)
    if not ok then
        safeMode = true
        DSL.Print("|cffff4444error, /mcast disabled for this session:|r " .. tostring(name))
        return
    end

    if status == "cast" then
        lastActionAt = GetTime()
        DSL.Debug("cast " .. tostring(name) .. " @ " .. tostring(unit))
        DSL.Cast(name, unit)
    elseif status == "pool" then
        lastActionAt = GetTime()   -- pooling is a decision; suppress later lines
        DSL.Debug("pooling")
    else
        DSL.Debug("no clause matched")
    end
end

function DSL.SetSafeMode(on)
    safeMode = on and true or false
end

--[[---------------------------------------------------------------------------
    MacroDSL — /mdsl

    A DSL people author in is only as good as its diagnostics, and "nothing
    happened" is a terrible failure mode on a rotation button. /mdsl explain
    is the answer: it prints every clause, every condition, whether each
    passed, and what the engine decided.

        /mdsl explain                 explain the macro currently being edited
        /mdsl explain <macro name>    explain a macro by name
        /mdsl explain /mcast [..] X   explain a body typed inline
        /mdsl check <spell text>      test name resolution and report ambiguity
        /mdsl debug                   toggle per-cast logging
        /mdsl safe                    toggle stock-casting fallback

    There is no alias command. Spell IDs and unique prefixes cover the same
    ground without a persisted naming scheme — and FrameXML has no
    SavedVariables, so persisting one meant a custom CVar and a serialisation
    format for no real gain.
-----------------------------------------------------------------------------]]

if MACRODSL_SHADOWED then return end

local DSL = MacroDSL

--[[ Output helpers ------------------------------------------------------- ]]

local function FindMacroBody(name)
    for i = 1, 36 + 18 do
        local macroName = GetMacroInfo(i)
        if macroName and macroName:lower() == name:lower() then
            return GetMacroBody(i)
        end
    end
    return nil
end

local function CastLine(body)
    if not body then return nil end
    for line in body:gmatch("[^\r\n]+") do
        local rest = line:match("^%s*/mcast%s+(.+)$") or line:match("^%s*/mc%s+(.+)$")
        if rest then return rest end
    end
    return nil
end

local function Explain(input)
    local body = input
    if input == "" then
        local id = MacroFrame and MacroFrame.selectedMacro
        body = id and GetMacroBody(id)
        if not body then
            DSL.Print("no macro selected — open the macro frame or name one")
            return
        end
    elseif not input:find("^/") then
        body = FindMacroBody(input)
        if not body then
            DSL.Print("no macro named '" .. input .. "'")
            return
        end
    end

    local line = CastLine(body) or body
    DSL.Print("explaining: " .. line)
    if DSL.addonMode then
        DSL.Print("|cffff8800addon mode — this only simulates; nothing is cast "
            .. "and /mcast is not registered|r")
    end

    local trace = {}
    local ok, name, unit, status = pcall(DSL.Select, line, trace)
    for _, entry in ipairs(trace) do DSL.Print(entry) end

    if not ok then
        DSL.Print("|cffff4444evaluation error:|r " .. tostring(name))
    elseif status == "cast" then
        -- "would cast", never "cast": explain always simulates, even in a full
        -- FrameXML install. Saying "cast" here reads as a report of something
        -- that happened.
        DSL.Print("|cff44ff44result:|r would cast " .. name .. " on " .. tostring(unit))
    elseif status == "pool" then
        DSL.Print("|cff66ccffresult:|r would pool — nothing cast this press")
    else
        DSL.Print("|cffff8800result:|r no clause matched — nothing would be cast")
    end
end

local function Check(text)
    local name, reason = DSL.ResolveVerbose(text)
    if name then
        DSL.Print("'" .. text .. "' -> |cff44ff44" .. name .. "|r")
    else
        DSL.Print("'" .. text .. "' -> |cffff4444" .. tostring(reason) .. "|r")
    end
end

--[[ Dispatch ------------------------------------------------------------- ]]

SLASH_MACRODSL1 = "/mdsl"
SLASH_MACRODSL2 = "/macrodsl"

SlashCmdList["MACRODSL"] = function(msg)
    msg = DSL.Trim(msg) or ""
    local cmd, rest = msg:match("^(%S*)%s*(.*)$")
    cmd = (cmd or ""):lower()

    if cmd == "explain" then
        Explain(DSL.Trim(rest) or "")
    elseif cmd == "check" then
        Check(DSL.Trim(rest) or "")
    elseif cmd == "debug" then
        DSL.debug = not DSL.debug
        DSL.Print("debug " .. (DSL.debug and "on" or "off"))
    elseif cmd == "safe" then
        DSL.safe = not DSL.safe
        DSL.SetSafeMode(DSL.safe)
        DSL.Print("safe mode " .. (DSL.safe and "on (stock casting)" or "off"))
    else
        DSL.Print("MacroDSL " .. DSL.VERSION)
        DSL.Print("  /mdsl explain [macro name | body]   why did it do that")
        DSL.Print("  /mdsl check <spell>                 test name resolution")
        DSL.Print("  /mdsl debug | safe")
    end
end

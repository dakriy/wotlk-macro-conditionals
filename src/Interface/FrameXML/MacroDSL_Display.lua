--[[---------------------------------------------------------------------------
    MacroDSL — action button display

    Makes a /mcast macro's button show the ability the next press will actually
    use, with its cooldown sweep, instead of whatever static icon the macro's
    #showtooltip resolves to.

    This does NOT go through GetMacroSpell. That function exists in Wow.exe but
    is referenced nowhere in FrameXML — verified across the whole extracted
    corpus — see TECHNICAL_DETAILS.md. Action buttons resolve their appearance
    from the C action-slot API against the slot ID:

        ActionButton.lua:169   local texture = GetActionTexture(action)
        ActionButton.lua:347   local start, duration = GetActionCooldown(self.action)

    So the only way in is to let Blizzard's code run and then overwrite the
    result. Both entry points are globals, so we post-hook them:

        ActionButton_Update(self)            sets _G[name.."Icon"]
        ActionButton_UpdateCooldown(self)    sets _G[name.."Cooldown"]

    Post-hooking rather than replacing means that if our evaluation fails, the
    button keeps whatever the stock code produced. This is cosmetic code; it
    must never be able to break a button.
-----------------------------------------------------------------------------]]

if MACRODSL_SHADOWED then return end

local DSL = MacroDSL

local THROTTLE = 0.15
local installed = false
local cache = {}   -- action slot -> { at = timestamp, spell = name }

-- Pull the /mcast body out of whatever macro sits in an action slot.
-- GetActionInfo returns type, id, subType; for macros id is the macro index.
local function ActionBody(action)
    if not action or not HasAction or not HasAction(action) then return nil end
    local actionType, id = GetActionInfo(action)
    if actionType ~= "macro" or not id then return nil end
    return GetMacroBody(id)
end

local function CastLine(body)
    if not body then return nil end
    for line in body:gmatch("[^\r\n]+") do
        local rest = line:match("^%s*/mcast%s+(.+)$") or line:match("^%s*/mc%s+(.+)$")
        if rest then return rest end
    end
    return nil
end

-- The spell this action slot would cast right now, or nil.
local function CurrentSpell(action)
    local line = CastLine(ActionBody(action))
    if not line then return nil end

    local now = GetTime()
    local hit = cache[action]
    if hit and (now - hit.at) < THROTTLE then return hit.spell end

    local ok, name, _, status = pcall(DSL.Select, line, nil)
    if not ok then return nil end

    -- While pooling there is no spell to show. Hold the previous one rather
    -- than blanking the button: pooling is a normal state, and a button that
    -- goes empty mid-rotation reads as broken.
    if status ~= "cast" then
        name = hit and hit.spell or nil
    end

    cache[action] = { at = now, spell = name }
    return name
end

local function UpdateIcon(self)
    if not self or not self.action then return end
    local spell = CurrentSpell(self.action)
    if not spell then return end
    local _, _, texture = GetSpellInfo(spell)
    if not texture then return end
    local icon = _G[self:GetName() .. "Icon"]
    if icon then
        icon:SetTexture(texture)
        icon:Show()
    end
end

local function UpdateCooldown(self)
    if not self or not self.action then return end
    local spell = CurrentSpell(self.action)
    if not spell then return end
    local start, duration, enable = GetSpellCooldown(spell)
    if not start then return end
    local cooldown = _G[self:GetName() .. "Cooldown"]
    if cooldown and CooldownFrame_SetTimer then
        CooldownFrame_SetTimer(cooldown, start, duration, enable or 1)
    end
end

function DSL.InstallDisplayHook()
    if installed or DSL.addonMode then return end
    if type(hooksecurefunc) ~= "function"
        or type(ActionButton_Update) ~= "function"
        or type(ActionButton_UpdateCooldown) ~= "function" then
        DSL.Print("|cffff8800action button hooks unavailable — icons will be static|r")
        return
    end
    hooksecurefunc("ActionButton_Update", UpdateIcon)
    hooksecurefunc("ActionButton_UpdateCooldown", UpdateCooldown)
    installed = true
end

-- Nudge the buttons when the things our conditions read actually change,
-- otherwise the icon only refreshes on Blizzard's own update triggers.
local BARS = {
    "ActionButton", "MultiBarBottomLeftButton", "MultiBarBottomRightButton",
    "MultiBarRightButton", "MultiBarLeftButton",
}

local watcher = CreateFrame("Frame")
watcher:RegisterEvent("PLAYER_LOGIN")
watcher:RegisterEvent("UNIT_AURA")
watcher:RegisterEvent("UNIT_POWER")
watcher:RegisterEvent("PLAYER_TARGET_CHANGED")
watcher:RegisterEvent("ACTIONBAR_UPDATE_COOLDOWN")
watcher:SetScript("OnEvent", function(self, event, unit)
    if event == "PLAYER_LOGIN" then
        DSL.InstallDisplayHook()
        return
    end
    if (event == "UNIT_AURA" or event == "UNIT_POWER")
        and unit ~= "player" and unit ~= "target" then
        return
    end
    if type(ActionButton_Update) ~= "function" then return end
    for _, bar in ipairs(BARS) do
        for i = 1, 12 do
            local button = _G[bar .. i]
            if button and button.action then ActionButton_Update(button) end
        end
    end
end)

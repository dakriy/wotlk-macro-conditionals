--[[---------------------------------------------------------------------------
    MacroDSL — parser

    The grammar is Blizzard's, unchanged. We only add condition tokens.

        body     := clause (';' clause)*
        clause   := group* spell
        group    := '[' cond (',' cond)* ']'
        cond     := '@' selector | 'target=' unit | ['no'] name [':' arg] [op value]

    Blizzard semantics, preserved:
        ';'  separates clauses; the first clause whose conditions pass wins.
        Multiple bracket groups on one clause are OR'd.
        Conditions inside one group are AND'd.
        A clause with no groups always passes.

    That fallthrough behaviour is already a priority list, which is why this
    project adds no new syntax of its own.
-----------------------------------------------------------------------------]]

if MACRODSL_SHADOWED then return end

local DSL = MacroDSL

-- Longest first: ">=" must be tested before ">".
local OPERATORS = { ">=", "<=", "==", "~=", "!=", ">", "<", "=" }

-- Split on a separator, ignoring separators inside parentheses or quotes.
-- Needed so that [lua:foo(a, b)] survives the comma split intact.
local function SplitTopLevel(text, sep)
    local parts, depth, quote, start = {}, 0, nil, 1
    for i = 1, #text do
        local ch = text:sub(i, i)
        if quote then
            if ch == quote then quote = nil end
        elseif ch == '"' or ch == "'" then
            quote = ch
        elseif ch == "(" or ch == "[" then
            depth = depth + 1
        elseif ch == ")" or ch == "]" then
            depth = depth - 1
        elseif ch == sep and depth == 0 then
            parts[#parts + 1] = text:sub(start, i - 1)
            start = i + 1
        end
    end
    parts[#parts + 1] = text:sub(start)
    return parts
end

-- Split "a>=3" into head "a", op ">=", value "3".
local function SplitOperator(text)
    for _, op in ipairs(OPERATORS) do
        local s, e = text:find(op, 1, true)
        if s then
            return DSL.Trim(text:sub(1, s - 1)), op, DSL.Trim(text:sub(e + 1))
        end
    end
    return DSL.Trim(text), nil, nil
end

-- "40" -> 40, ""   |   "20%" -> 20, "%"   |   "4s" -> 4, "s"
-- Non-numeric values come back as (nil, nil, raw).
local function ParseValue(text)
    if not text or text == "" then return nil, nil, nil end
    local num, suffix = text:match("^(%-?[%d%.]+)%s*([%%s]?)$")
    if not num then return nil, nil, text end
    return tonumber(num), suffix, text
end

-- Parse one condition into a table, or return nil for an empty token.
local function ParseCondition(text)
    text = DSL.Trim(text)
    if not text or text == "" then return nil end

    -- Unit selectors: @focus, @mouseover, @lowest:party, target=focus
    local sel = text:match("^@(.+)$") or text:match("^target%s*=%s*(.+)$")
    if sel then
        local name, arg = sel:match("^([^:]+):(.+)$")
        return { selector = DSL.Trim(name or sel), selectorArg = DSL.Trim(arg) }
    end

    local head, op, rawValue = SplitOperator(text)
    local name, arg = head:match("^([%a][%w_]*):(.+)$")
    if not name then name = head end
    name = (name or ""):lower()
    arg  = DSL.Trim(arg)

    local cond = { name = name, arg = arg, op = op, negated = false }
    cond.value, cond.suffix, cond.rawValue = ParseValue(rawValue)

    -- "nobuff" -> negated "buff". Only strip "no" when what remains is a
    -- condition we actually know, so stock tokens like "nodead" pass through
    -- untouched to Blizzard's own parser.
    if not DSL.conditions[name] and not DSL.flags[name] then
        local stripped = name:match("^no(.+)$")
        if stripped and (DSL.conditions[stripped] or DSL.flags[stripped]) then
            cond.name = stripped
            cond.negated = true
        end
    end

    return cond
end

-- Parse one clause: leading bracket groups, then the spell text.
local function ParseClause(text)
    text = DSL.Trim(text) or ""
    local groups, flags, pos = {}, {}, 1

    while true do
        local s, e, inner = text:find("^%s*%[(.-)%]", pos)
        if not s then break end
        local conds = {}
        for _, token in ipairs(SplitTopLevel(inner or "", ",")) do
            local cond = ParseCondition(token)
            if cond then
                -- Clause modifiers are pulled out of the condition list so
                -- they still apply when the group they sit in evaluates false.
                if cond.name and DSL.flags[cond.name] then
                    flags[cond.name] = not cond.negated
                else
                    conds[#conds + 1] = cond
                end
            end
        end
        groups[#groups + 1] = conds
        pos = e + 1
    end

    return {
        groups = groups,
        flags  = flags,
        spell  = DSL.Trim(text:sub(pos)) or "",
    }
end

-- Parse a full macro command body into a list of clauses.
-- Results are cached by body text: the display hook re-evaluates often, and
-- parsing the same string every frame is pure waste.
local parseCache, parseCacheCount = {}, 0

function DSL.Parse(body)
    body = body or ""
    local hit = parseCache[body]
    if hit then return hit end

    local clauses = {}
    for _, chunk in ipairs(SplitTopLevel(body, ";")) do
        if DSL.Trim(chunk) ~= "" then
            clauses[#clauses + 1] = ParseClause(chunk)
        end
    end

    if parseCacheCount > 200 then
        parseCache, parseCacheCount = {}, 0
    end
    parseCache[body] = clauses
    parseCacheCount = parseCacheCount + 1
    return clauses
end

function DSL.FlushParseCache()
    parseCache, parseCacheCount = {}, 0
end

local ADDON, ns = ...

-- Reads what an item or enchant does from the client's effect text: short
-- labels ("+25 Agi"), stat tags the roles weigh, and the "line" an item
-- competes on (the best item on a line for your level wins).

local GetItemInfo   = (C_Item and C_Item.GetItemInfo) or GetItemInfo
local GetItemSpell  = (C_Item and C_Item.GetItemSpell) or GetItemSpell
local GetSpellDesc  = (C_Spell and C_Spell.GetSpellDescription) or GetSpellDescription

local effectCache = {}

-- Short stat summary ("+25 Agi, +5% XP") parsed from the client's spell text.
local KEYS = {
    { "experience", "XP" }, { "resist", "resist" },
    { "ranged attack power", "RAP" }, { "attack power", "AP" },
    { "damage and healing", "spell power" }, { "healing", "healing" },
    { "fire", "fire dmg" }, { "frost", "frost dmg" }, { "shadow", "shadow dmg" },
    { "holy", "holy dmg" }, { "nature", "nature dmg" }, { "arcane", "arcane dmg" },
    { "spell damage", "spell dmg" }, { "critical", "crit" }, { "dodge", "dodge" },
    { "parry", "parry" }, { "block", "block" }, { "defense", "defense" }, { "armor", "armor" },
    { "attack and casting speed", "haste" }, { "casting speed", "haste" }, { "attack speed", "haste" },
    { "haste", "haste" }, { "chance to hit", "hit" },
    { "mount speed", "mount speed" }, { "speed", "speed" },
    { "strength", "Str" }, { "agility", "Agi" }, { "stamina", "Sta" }, { "intellect", "Int" }, { "spirit", "Spi" },
    { "maximum mana", "max mana" }, { "mana", "mana" }, { "maximum health", "max HP" }, { "health", "HP" },
    { "ranged damage", "ranged dmg" }, { "damage", "weapon dmg" }, { "hit", "hit" }, { "expertise", "expertise" },
}
local CORE = { strength = "Str", agility = "Agi", stamina = "Sta", intellect = "Int", spirit = "Spi" }

local function Labels(phrase)
    -- "stamina and spirit" -> both
    phrase = phrase:gsub("%s*and%s*$", "")
    local a, b = phrase:match("(%a+) and (%a+)%s*$")
    if a and CORE[a] and CORE[b] then return { CORE[a], CORE[b] } end
    for _, k in ipairs(KEYS) do
        if phrase:find(k[1], 1, true) then return { k[2] } end
    end
end

-- -> list of { sign, n, pct, label } and the lowered text
function ns.ParseEffects(desc)
    local t = desc:lower()
    local out, seen = {}, {}
    local function add(sign, n, pct, label)
        n = tostring(n):gsub("%.$", "")
        local frag = sign .. n .. pct .. " " .. label
        if not seen[frag] then
            seen[frag] = true
            out[#out + 1] = { sign = sign, n = n, pct = pct, label = label, text = frag }
        end
    end
    for n in t:gmatch("(%d+%.?%d*) mana every 5") do add("+", n, "", "mp5") end
    for n in t:gmatch("(%d+%.?%d*) mana per 5") do add("+", n, "", "mp5") end
    for n in t:gmatch("(%d+%.?%d*) mana [%a%s]-every 5") do add("+", n, "", "mp5") end
    for n in t:gmatch("(%d+%.?%d*) health every 5") do add("+", n, "", "hp5") end
    for phrase, _, n, pct in t:gmatch("([%a%s',]+) by ([%a%s]-)(%d+%.?%d*)(%%?)") do
        local sign = (phrase:find("reduc") or phrase:find("decreas")) and "-" or "+"
        for _, l in ipairs(Labels(phrase) or {}) do add(sign, n, pct, l) end
    end
    for n, pct, phrase in t:gmatch("gain (%d+%.?%d*)(%%?) ([%a%s']+)") do
        phrase = phrase:gsub(" for .*$", "")
        for _, l in ipairs(Labels(phrase) or {}) do add("+", n, pct, l) end
    end
    for n in t:gmatch("(%d+%.?%d*)%%%s*[%a%s]-experience") do add("+", n, "%", "XP") end
    for a, b in t:gmatch("(%d+)%s*%-%s*(%d+) damage") do
        local frag = a .. "-" .. b .. " dmg"
        if not seen[frag] and #out == 0 then
            seen[frag] = true
            out[#out + 1] = { sign = "", label = "dmg", text = frag }
        end
    end
    return out, t
end

function ns.Concise(desc)
    local list, t = ns.ParseEffects(desc)
    if #list == 0 then return nil end
    local parts = {}
    for _, e in ipairs(list) do parts[#parts + 1] = e.text end
    local s = table.concat(parts, ", ")
    -- A proc: "often", "chance on hit", or "chance to <do something>", but not
    -- the stats "chance to hit / crit / dodge / parry / block / be ...".
    local proc = t:find("often") or t:find("chance on")
    for verb in t:gmatch("chance to (%a+)") do
        if not ({ hit = true, crit = true, critically = true, dodge = true, parry = true, block = true, be = true, get = true })[verb] then
            proc = true
        end
    end
    if proc then s = "proc: " .. s end
    return s
end

function ns.FullEffect(it)
    local spellID
    if it.kind == "spell" then spellID = it.id else spellID = select(2, GetItemSpell(it.id)) end
    local d = spellID and GetSpellDesc and GetSpellDesc(spellID)
    if d and d ~= "" then return (d:gsub("[\r\n]+", " ")) end
end

-- Effect labels -> stat tags (what the roles weigh).
local LABEL_TAG = {
    XP = { "xp" }, Str = { "str" }, Agi = { "agi" }, Sta = { "sta" }, Int = { "int" }, Spi = { "spi" },
    AP = { "ap" }, RAP = { "ap" }, ["spell power"] = { "sp", "heal" }, healing = { "heal" },
    ["fire dmg"] = { "fire" }, ["frost dmg"] = { "frost" }, ["shadow dmg"] = { "shadow" },
    ["holy dmg"] = { "holy" }, ["nature dmg"] = { "nature" }, ["arcane dmg"] = { "arcane" },
    ["spell dmg"] = { "sp" }, crit = { "crit" }, dodge = { "armor" }, parry = { "armor" },
    block = { "armor" }, defense = { "armor" }, armor = { "armor" }, ["mount speed"] = { "speed" },
    speed = { "speed" }, ["max mana"] = { "int" }, ["max HP"] = { "hp" }, HP = { "hp" },
    hp5 = { "hpregen" }, mp5 = { "mp5" }, ["ranged dmg"] = { "scope" }, ["weapon dmg"] = { "stone" },
    hit = { "hit" }, expertise = { "hit" }, haste = { "haste" },
}

function ns.ParseTags(desc)
    local tags, seen = {}, {}
    for _, e in ipairs((ns.ParseEffects(desc))) do
        if e.sign == "+" then
            for _, tag in ipairs(LABEL_TAG[e.label] or {}) do
                if not seen[tag] then seen[tag] = true; tags[#tags + 1] = tag end
            end
        end
    end
    table.sort(tags)
    return tags
end

-- An item's stat tags, read from the client's effect text (Forever changed
-- many Classic items, e.g. Smoked Sagefish is now XP + spell damage). A
-- built-in item falls back to its own list while the text isn't readable.
-- Returns tags, fromClient; tags is nil while a ForeverDB item is loading.
local tagCache, tagWait = {}, {}
function ns.Tags(it)
    local key = ns.Key(it)
    local c = tagCache[key]
    if c then
        if #c > 0 or not it.s then return c, true end
        return it.s, false
    end
    local spellID
    if it.kind == "spell" then spellID = it.id else spellID = select(2, GetItemSpell(it.id)) end
    if not spellID then
        if it.kind ~= "spell" and GetItemInfo(it.id) then tagCache[key] = {} end
        if it.s then return it.s, false end
        return tagCache[key], tagCache[key] ~= nil
    end
    local d = GetSpellDesc and GetSpellDesc(spellID)
    if not d or d == "" then
        if not tagWait[key] then
            tagWait[key] = GetTime()
            if C_Spell and C_Spell.RequestLoadSpellData then pcall(C_Spell.RequestLoadSpellData, spellID) end
        elseif GetTime() - tagWait[key] > 8 then
            tagCache[key] = {}
        end
        if it.s then return it.s, false end
        return tagCache[key], tagCache[key] ~= nil
    end
    tagCache[key] = ns.ParseTags(d)
    if #tagCache[key] == 0 and it.s then return it.s, false end
    return tagCache[key], true
end

-- Items on one line replace each other (the best one for your level wins).
-- Weapon stones, permanent upgrades and enchant spells keep their own lines
-- (a sharpening stone and a weightstone give the same stat to different weapons).
local KEEP_LINE = { weapon = true, gear = true }
function ns.Line(it)
    if it.line and (KEEP_LINE[it.c] or it.kind == "spell") then return it.line end
    if it.autoLine then return it.autoLine end
    local tags, fromClient = ns.Tags(it)
    if not tags then return "?" end
    local l
    if fromClient or not it.line then
        local sorted = {}
        for _, t in ipairs(tags) do sorted[#sorted + 1] = t end
        table.sort(sorted)
        l = table.concat(sorted, "+")
    else
        l = it.line
    end
    if it.c == "enchant" then l = ((it.n or ""):match("^Enchant (.-) %-") or "") .. ":" .. l end
    if fromClient then it.autoLine = l end
    return l
end

function ns.EffectText(it)
    local key = ns.Key(it)
    if effectCache[key] then return effectCache[key] end
    local d = ns.FullEffect(it)
    if d then
        local short = ns.Concise(d)
        if not short then
            short = d:match("^(.-)%.") or d
            if #short > 48 then short = short:sub(1, 46) .. "…" end
        end
        effectCache[key] = short
        return short
    end
    local parts = {}
    for _, k in ipairs(ns.Tags(it) or {}) do parts[#parts + 1] = ns.STAT_LABELS[k] or k end
    if #parts == 0 then return "" end
    return "+" .. table.concat(parts, " / ")
end

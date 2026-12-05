local ADDON, ns = ...

-- Adds WoW Forever's consumables from the ForeverDB addon (load-on-demand,
-- global ForeverDB, items in ForeverDB.item[id] = { name, ?, reqLevel, ?,
-- class, subclass, ... }). Stats aren't in it: they're read from each item's
-- effect text in the client (ns.Tags). Without ForeverDB, BuffShop keeps its
-- own Classic list.

local SUBCLASS = { [1] = "potion", [2] = "elixir", [3] = "flask", [4] = "scroll", [5] = "food", [6] = "enhance" }

local SKIP = { "%[DNT%]", "^OLD", "Endless", "Template", "^Scroll: ", "Noggenfogger", "Test", "Perishable", "Expiring" }

local SOURCE = {
    potion = "alch", elixir = "alch", flask = "alch", food = "cook",
    scroll = "drop", weapon = "ah", gear = "ah", enchant = "enchanter",
}

-- Enchant scrolls have no level: suggest one from the tier word.
local TIERS = {
    { "^Inferior", 1 }, { "^Minor", 5 }, { "^Lesser", 15 }, { "^Greater", 35 }, { "^Superior", 45 },
    { "^Major", 55 }, { "^Mighty", 55 }, { "^Excellent", 55 }, { "^Grand", 55 }, { "^Living", 55 },
}
local function EnchantLevel(name)
    local tail = name:match(" %- (.+)$") or ""
    for _, t in ipairs(TIERS) do
        if tail:find(t[1]) then return t[2] end
    end
    return 25
end

local function Category(sub, name)
    local c = SUBCLASS[sub]
    if c == "enhance" then
        if name:find("^Enchant ") then return "enchant" end
        if name:find("Armor Kit") or name:find("Armor Patch") or name:find("Spike")
            or name:find("Scope") or name:find("Counterweight") or name:find("Spurs") then
            return "gear"
        end
        return "weapon"
    end
    if c == "scroll" and name:find("^Scroll of Imbue") then return "weapon" end
    return c
end

local function Skip(name)
    for _, p in ipairs(SKIP) do
        if name:find(p) then return true end
    end
end

function ns.LoadForeverDB()
    if ns.fdbState then return ns.fdbState == "loaded" end
    ns.fdbState = "missing"
    if BuffShopDB and BuffShopDB.useForeverDB == false then ns.fdbState = "off" return false end

    if type(_G.ForeverDB) ~= "table" then
        local load = (C_AddOns and C_AddOns.LoadAddOn) or LoadAddOn
        if load then pcall(load, "ForeverDB") end
    end
    local D = _G.ForeverDB
    if type(D) ~= "table" or type(D.item) ~= "table" then return false end

    -- Same name twice (an old copy of an item): keep the lower-level one.
    local byName = {}
    for id, rec in pairs(D.item) do
        if type(id) == "number" and type(rec) == "table" and rec[5] == 0 and type(rec[1]) == "string" then
            local cur = byName[rec[1]]
            local lvl = tonumber(rec[3]) or 1
            if not cur or lvl < cur.lvl or (lvl == cur.lvl and id > cur.id) then byName[rec[1]] = { id = id, lvl = lvl } end
        end
    end

    -- Enchanting formulas (class 9, subclass 8), to search the AH for the
    -- formula of an enchant rather than the scroll.
    ns.formulas = {}
    for id, rec in pairs(D.item) do
        if type(id) == "number" and type(rec) == "table" and rec[5] == 9 and rec[6] == 8 and type(rec[1]) == "string" then
            ns.formulas[#ns.formulas + 1] = { id = id, n = rec[1] }
        end
    end

    local added = 0
    for id, rec in pairs(D.item) do
        if type(id) == "number" and type(rec) == "table" and rec[5] == 0 and SUBCLASS[rec[6]]
            and not ns.byId[id] and type(rec[1]) == "string" and not Skip(rec[1])
            and byName[rec[1]] and byName[rec[1]].id == id then
            local name = rec[1]
            local c = Category(rec[6], name)
            if c then
                local it = { id = id, n = name, c = c, auto = true, l = tonumber(rec[3]) or 1, src = SOURCE[c] }
                if c == "enchant" then it.avail = EnchantLevel(name) end
                ns.AddItem(it)
                added = added + 1
            end
        end
    end
    if added > 0 then
        -- Enchants are scroll items in Forever: drop the Classic enchant spells.
        for i = #ns.items, 1, -1 do
            if ns.items[i].kind == "spell" then table.remove(ns.items, i) end
        end
    end
    ns.fdbState = "loaded"
    ns.fdbCount = added
    return true
end

-- The formula that teaches an enchant: its itemID when known, and the name
-- to search otherwise. Forever renamed some enchants, and ForeverDB keeps
-- some formulas under their old names, so client names are checked too.
local function ClientName(id)
    local get = (C_Item and C_Item.GetItemInfo) or GetItemInfo
    local name = get and get(id)
    if not name and C_Item and C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, id) end
    return name
end

function ns.FormulaFor(it, name)
    if not it or it.c ~= "enchant" then return end
    name = name or it.n
    local want = "Formula: " .. name
    if it.formula then return it.formula, want end
    local list = ns.formulas or {}
    -- Forever renamed Mana to Intellect and Health to Stamina on some enchants.
    local olds = { [want] = true }
    olds[(want:gsub("Intellect$", "Mana"))] = true
    olds[(want:gsub("Stamina$", "Health"))] = true
    for _, f in ipairs(list) do
        if olds[f.n] then it.formula = f.id return f.id, want end
    end
    for _, f in ipairs(list) do
        if ClientName(f.id) == want then it.formula = f.id return f.id, want end
    end
    return nil, want
end

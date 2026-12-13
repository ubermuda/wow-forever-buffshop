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

-- WoW Forever's items and recipes, read from a ForeverDB table.
-- -> items (BuffShop item tables), recipes (list of { id, n, sub, makes, known })
local function Collect(D)
    -- Same name twice (an old copy of an item): keep the lower-level one.
    local byName = {}
    for id, rec in pairs(D.item) do
        if type(id) == "number" and type(rec) == "table" and rec[5] == 0 and type(rec[1]) == "string" then
            local cur = byName[rec[1]]
            local lvl = tonumber(rec[3]) or 1
            if not cur or lvl < cur.lvl or (lvl == cur.lvl and id > cur.id) then byName[rec[1]] = { id = id, lvl = lvl } end
        end
    end

    -- Recipes (class 9): "Recipe: X", "Formula: X", "Pattern: X"... by what they make, X.
    local recipes = {}
    for id, rec in pairs(D.item) do
        if type(id) == "number" and type(rec) == "table" and rec[5] == 9 and type(rec[1]) == "string" then
            local makes = rec[1]:match("^[^:]+: (.+)$")
            if makes and not Skip(rec[1]) and not rec[1]:find("Deprecated") and not rec[1]:find("%[PH%]") then
                local known = (D.vend and D.vend[id] or D.drop and D.drop[id] or D.rew and D.rew[id]
                    or D.odrop and D.odrop[id] or D.idrop and D.idrop[id]) and true or false
                recipes[#recipes + 1] = { id = id, n = rec[1], sub = rec[6], makes = makes, known = known }
            end
        end
    end
    table.sort(recipes, function(a, b) return a.id < b.id end)

    local items = {}
    for id, rec in pairs(D.item) do
        if type(id) == "number" and type(rec) == "table" and rec[5] == 0 and SUBCLASS[rec[6]]
            and type(rec[1]) == "string" and not Skip(rec[1])
            and byName[rec[1]] and byName[rec[1]].id == id then
            local name = rec[1]
            local c = Category(rec[6], name)
            if c then
                local it = { id = id, n = name, c = c, l = tonumber(rec[3]) or 1 }
                if c == "enchant" then it.avail = EnchantLevel(name) end
                items[#items + 1] = it
            end
        end
    end
    table.sort(items, function(a, b) return a.id < b.id end)
    return items, recipes
end

-- Puts items and recipes in BuffShop's lists.
local function Apply(items, recipes)
    ns.recipes, ns.recipeList = {}, {}
    for _, r in ipairs(recipes) do
        ns.recipeList[#ns.recipeList + 1] = r
        local cur = ns.recipes[r.makes]
        -- Two recipes for one item (an old copy, one per faction): prefer one with a known source.
        if not cur or (r.known and not cur.known) or (r.known == cur.known and r.id < cur.id) then ns.recipes[r.makes] = r end
    end
    local added = 0
    for _, t in ipairs(items) do
        if not ns.byId[t.id] then
            ns.AddItem({ id = t.id, n = t.n, c = t.c, auto = true, l = t.l, avail = t.avail, src = SOURCE[t.c] })
            added = added + 1
        end
    end
    if added > 0 then
        -- Enchants are scroll items in Forever: drop the Classic enchant spells.
        for i = #ns.items, 1, -1 do
            if ns.items[i].kind == "spell" then table.remove(ns.items, i) end
        end
    end
    return added
end

-- ---------------------------------------------------------------------------
-- BuffShop's copy of what it uses from ForeverDB
-- ---------------------------------------------------------------------------
-- ForeverDB is about 13 MB of Lua: loading it freezes the game for a second or
-- more. BuffShop needs a small part (its consumables, their recipes, where they
-- come from), so it keeps that part in BuffShopDB.fdb, one copy per faction
-- (vendor lists differ). ForeverDB is only loaded to build the first copy;
-- after that the copy is refreshed when something else loads ForeverDB, or on
-- /bshop refreshdb.
local FORMAT = 3   -- 3: where to get the DIY heirloom base items

-- Saved as arrays, not keyed tables: a third of the size on disk.
--   item:   { id, name, category, level, enchantLevel or false }
--   recipe: { id, name, subclass, hasKnownSource }
local function PackItems(items)
    local out = {}
    for i, t in ipairs(items) do out[i] = { t.id, t.n, t.c, t.l, t.avail or false } end
    return out
end
local function UnpackItems(rows)
    local out = {}
    for i, r in ipairs(rows) do out[i] = { id = r[1], n = r[2], c = r[3], l = r[4], avail = r[5] or nil } end
    return out
end
local function PackRecipes(recipes)
    local out = {}
    for i, r in ipairs(recipes) do out[i] = { r.id, r.n, r.sub, r.known and true or false } end
    return out
end
local function UnpackRecipes(rows)
    local out = {}
    for i, r in ipairs(rows) do
        out[i] = { id = r[1], n = r[2], sub = r[3], known = r[4], makes = r[2]:match("^[^:]+: (.+)$") or r[2] }
    end
    return out
end
local function InstalledVersion()
    local get = (C_AddOns and C_AddOns.GetAddOnMetadata) or GetAddOnMetadata
    if not get then return nil end
    local ok, v = pcall(get, "ForeverDB", "Version")
    return ok and v or nil
end

local function Faction()
    return (UnitFactionGroup and UnitFactionGroup("player")) or "Neutral"
end

local function Copy()
    local all = BuffShopDB and BuffShopDB.fdb
    local c = type(all) == "table" and all[Faction()]
    if type(c) == "table" and c.format == FORMAT and type(c.items) == "table" and type(c.recipes) == "table" then return c end
end

-- Builds the copy from a loaded ForeverDB table and saves it.
local function Build(D)
    local items, recipes = Collect(D)
    local copy = { format = FORMAT, version = InstalledVersion(), built = time and time() or 0,
                   items = PackItems(items), recipes = PackRecipes(recipes) }
    if ns.BuildSourceCopy then copy.src, copy.rsrc = ns.BuildSourceCopy(D, items, recipes) end
    BuffShopDB.fdb = type(BuffShopDB.fdb) == "table" and BuffShopDB.fdb or {}
    BuffShopDB.fdb[Faction()] = copy
    return copy
end

local function LoadedDB()
    local D = _G.ForeverDB
    if type(D) == "table" and type(D.item) == "table" then return D end
end

local function Use(copy)
    ns.fdbCopy = copy
    ns.fdbCount = Apply(UnpackItems(copy.items), UnpackRecipes(copy.recipes))
    ns.fdbState = "loaded"
end

function ns.LoadForeverDB()
    if ns.fdbState then return ns.fdbState == "loaded" end
    ns.fdbState = "missing"
    if BuffShopDB and BuffShopDB.useForeverDB == false then ns.fdbState = "off" return false end

    local copy = Copy()
    local D = LoadedDB()
    if copy and not (D and copy.version ~= InstalledVersion()) then Use(copy) return true end
    if not D then
        -- No copy yet: load ForeverDB this once.
        local load = (C_AddOns and C_AddOns.LoadAddOn) or LoadAddOn
        if load then pcall(load, "ForeverDB") end
        D = LoadedDB()
        if not D then return false end
        if ns.Print then ns.Print("read ForeverDB once and kept what BuffShop needs; next time it opens straight away.") end
    end
    Use(Build(D))
    return true
end

-- Something else loaded ForeverDB (or it's newer than the copy): refresh the
-- copy for next time, after the loading settles.
function ns.RefreshForeverDBCopy(force)
    local D = LoadedDB()
    if not D and force then
        local load = (C_AddOns and C_AddOns.LoadAddOn) or LoadAddOn
        if load then pcall(load, "ForeverDB") end
        D = LoadedDB()
    end
    if not D or not BuffShopDB or BuffShopDB.useForeverDB == false then return false end
    local copy = Copy()
    if not force and copy and copy.version == InstalledVersion() then return false end
    Build(D)
    return true
end

local watch = CreateFrame("Frame")
watch:RegisterEvent("ADDON_LOADED")
watch:SetScript("OnEvent", function(_, _, name)
    if name == "ForeverDB" and BuffShopDB then
        C_Timer.After(2, function() ns.RefreshForeverDBCopy(false) end)
    end
end)

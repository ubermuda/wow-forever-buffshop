local ADDON, ns = ...

-- Where an item comes from, read from ForeverDB: vendors, drops, objects,
-- containers and quest rewards. For an enchant, the sources of its formula.
-- ForeverDB tables used (ids are numbers, chances in hundredths of a percent):
--   vend[item] = { npc, ... }            drop[item] = { npc, chance, ... }
--   odrop[item] = { object, chance, ... } idrop[item] = { container, chance, ... }
--   rew[item] = { quest, ... }           vendx[npc][item] = { p = price, r = { requirement, ... } }
--   npc[id] = { name, subname, minLevel, maxLevel }   nfac[npc] = "A" | "H" | "AH"
--   spm["c"..npc] = { [uiMapID] = { x, y, ... } } (tenths of a percent)
--   spw["c"..npc] = { { instance, worldX, worldY }, ... }

local MAX_VENDORS, MAX_DROPS, MAX_OTHER = 4, 3, 2

-- The loaded ForeverDB, if something loaded it. BuffShop doesn't load it for
-- this: it reads its own copy (ns.fdbCopy, see ForeverDBSource.lua).
local function DB()
    local D = _G.ForeverDB
    if type(D) == "table" and type(D.item) == "table" then return D end
end

local function CopyOf(kind, id)
    local copy = ns.fdbCopy
    local t = type(copy) == "table" and copy[kind]
    return type(t) == "table" and t[id] or nil
end

local function MapName(mapID)
    local info = mapID and C_Map and C_Map.GetMapInfo and C_Map.GetMapInfo(mapID)
    return info and info.name
end

-- Zone and position of an NPC (or nil): a map spot first, else its world spawn.
local placeCache = {}
local function Place(D, npc)
    if placeCache[npc] ~= nil then return placeCache[npc] or nil end
    local p
    local spm = D.spm and D.spm["c" .. npc]
    if type(spm) == "table" then
        for mapID, xy in pairs(spm) do
            if type(xy) == "table" and xy[1] and xy[2] then
                p = { map = mapID, x = xy[1] / 1000, y = xy[2] / 1000 }
                break
            end
        end
    end
    local spw = not p and D.spw and D.spw["c" .. npc]
    if type(spw) == "table" and type(spw[1]) == "table" and C_Map and C_Map.GetMapPosFromWorldPos and CreateVector2D then
        local s = spw[1]
        local ok, mapID, pos = pcall(C_Map.GetMapPosFromWorldPos, s[1], CreateVector2D(s[2], s[3]))
        if ok and mapID and pos then p = { map = mapID, x = pos.x, y = pos.y } end
    end
    if p then p.zone = MapName(p.map) end
    placeCache[npc] = p or false
    return p
end

local function NpcName(D, npc)
    local rec = D.npc and D.npc[npc]
    return type(rec) == "table" and rec[1] or ("NPC " .. npc)
end

local function ForMyFaction(D, npc)
    local f = D.nfac and D.nfac[npc]
    if type(f) ~= "string" then return true end
    local mine = UnitFactionGroup and UnitFactionGroup("player")
    if mine == "Alliance" then return f:find("A") ~= nil end
    if mine == "Horde" then return f:find("H") ~= nil end
    return true
end

local function Pct(chance)
    local p = chance / 100
    if p >= 10 then return ("%d%%"):format(math.floor(p + 0.5)) end
    if p >= 1 then return (("%.1f%%"):format(p):gsub("%.0%%", "%%")) end
    return (("%.2f%%"):format(p):gsub("0%%$", "%%"))
end

-- Pairs { id, chance, id, chance, ... } as a list sorted by chance (0: unknown).
local function Ranked(list, skip)
    local out = {}
    if type(list) ~= "table" then return out end
    for i = 1, #list - 1, 2 do
        local id, ch = list[i], tonumber(list[i + 1]) or 0
        if type(id) == "number" and not (skip and skip[id]) then out[#out + 1] = { id = id, chance = ch } end
    end
    table.sort(out, function(a, b) return a.chance > b.chance end)
    return out
end

-- Lines { text, kind } for one itemID, and the first place worth a waypoint.
local function SourcesOf(D, id)
    local lines, way = {}, nil
    local function Add(text, kind) lines[#lines + 1] = { text, kind } end
    local function Where(npc)
        local p = Place(D, npc)
        if p and not way then way = { map = p.map, x = p.x, y = p.y, title = NpcName(D, npc) } end
        return p and p.zone
    end

    local vend = D.vend and D.vend[id]
    if type(vend) == "table" then
        local shown, more = 0, 0
        for _, npc in ipairs(vend) do
            if type(npc) == "number" and ForMyFaction(D, npc) then
                if shown < MAX_VENDORS then
                    shown = shown + 1
                    local zone = Where(npc)
                    local x = D.vendx and D.vendx[npc] and D.vendx[npc][id]
                    local req = type(x) == "table" and type(x.r) == "table" and table.concat(x.r, ", ")
                    local t = "Sold by " .. NpcName(D, npc) .. (zone and (" · " .. zone) or "")
                    if req and req ~= "" then t = t .. " (" .. req:gsub("Requires ", "") .. ")" end
                    Add(t, "GOOD")
                else
                    more = more + 1
                end
            end
        end
        if more > 0 then Add(("…and %d more vendor%s"):format(more, more > 1 and "s" or ""), "GOOD") end
    end

    local sellers = {}
    for _, npc in ipairs(type(vend) == "table" and vend or {}) do sellers[npc] = true end
    local drops = Ranked(D.drop and D.drop[id], sellers)
    for i = 1, math.min(MAX_DROPS, #drops) do
        local d = drops[i]
        local zone = Where(d.id)
        Add(("Drops from %s%s%s"):format(NpcName(D, d.id), zone and (" (" .. zone .. ")") or "",
            d.chance > 0 and (" · " .. Pct(d.chance)) or ""), "VALUE")
    end
    if #drops > MAX_DROPS then Add(("…and %d more mobs"):format(#drops - MAX_DROPS), "VALUE") end

    local objs = Ranked(D.odrop and D.odrop[id])
    for i = 1, math.min(MAX_OTHER, #objs) do
        local o = D.obj and D.obj[objs[i].id]
        Add(("Found in %s%s"):format(type(o) == "table" and o[1] or "an object",
            objs[i].chance > 0 and (" · " .. Pct(objs[i].chance)) or ""), "VALUE")
    end

    local boxes = Ranked(D.idrop and D.idrop[id])
    for i = 1, math.min(MAX_OTHER, #boxes) do
        local b = D.item[boxes[i].id]
        Add(("Inside %s%s"):format(type(b) == "table" and b[1] or ("item " .. boxes[i].id),
            boxes[i].chance > 0 and (" · " .. Pct(boxes[i].chance)) or ""), "VALUE")
    end

    local rew = D.rew and D.rew[id]
    if type(rew) == "table" then
        for i = 1, math.min(MAX_OTHER, #rew) do
            local q = D.quest and D.quest[rew[i]]
            if type(q) == "table" and q[1] then
                Add(("Quest reward: %s%s"):format(q[1], q[2] and (" (" .. q[2] .. ")") or ""), "VALUE")
            end
        end
    end
    return lines, way
end

-- ---------------------------------------------------------------------------
-- Recipes
-- ---------------------------------------------------------------------------
local PROF_BY_SUB = {
    [1] = "Leatherworking", [2] = "Tailoring", [3] = "Engineering", [4] = "Blacksmithing", [5] = "Cooking",
    [6] = "Alchemy", [7] = "First Aid", [8] = "Enchanting", [9] = "Fishing",
}
-- BuffShop's own source tags for things crafted by a profession.
local PROF_BY_SRC = {
    alch = "Alchemy", cook = "Cooking", bs = "Blacksmithing", ench = "Enchanting", enchanter = "Enchanting",
    lw = "Leatherworking", eng = "Engineering",
}
local SUB_BY_PROF = {}
for sub, prof in pairs(PROF_BY_SUB) do SUB_BY_PROF[prof] = sub end

local function Profession(it)
    if it.c == "enchant" then return "Enchanting" end
    return PROF_BY_SRC[it.src]
end

-- ---------------------------------------------------------------------------
-- The player's professions, from the skill list. Names are English, so on
-- another client language, with no skill API, or with a skill section
-- collapsed (its lines don't show), the answer is "maybe": callers then
-- treat the profession as known.
-- ---------------------------------------------------------------------------
local profSet, profSure, profDirty = {}, false, true

local function ReadProfessions()
    profSet, profSure, profDirty = {}, false, false
    if not ns.isEnglish then return end
    if GetNumSkillLines and GetSkillLineInfo then
        local sure = true
        for i = 1, GetNumSkillLines() or 0 do
            local name, isHeader, isExpanded = GetSkillLineInfo(i)
            if isHeader then
                if not isExpanded then sure = false end
            elseif name then
                profSet[name] = true
            end
        end
        profSure = sure
    elseif GetProfessions and GetProfessionInfo then
        local list = { GetProfessions() }
        for i = 1, 6 do
            local idx = list[i]
            local name = idx and GetProfessionInfo(idx)
            if name then profSet[name] = true end
        end
        profSure = true
    end
end

-- true when the player has the profession, or when BuffShop can't tell.
function ns.HasProfession(prof)
    if not prof then return true end
    if profDirty then ReadProfessions() end
    if profSet[prof] then return true end
    return not profSure
end

local skillWatch = CreateFrame("Frame")
skillWatch:RegisterEvent("SKILL_LINES_CHANGED")
skillWatch:RegisterEvent("PLAYER_LOGIN")
skillWatch:SetScript("OnEvent", function()
    profDirty = true
    if ns.QueueRefresh then ns.QueueRefresh() end
end)

local function ClientName(id)
    local get = (C_Item and C_Item.GetItemInfo) or GetItemInfo
    local name = get and get(id)
    if not name and C_Item and C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, id) end
    return name
end

-- The recipe item that teaches an item: itemID, recipe name, profession.
-- Forever renamed a few things (Mana enchants to Intellect, Health to
-- Stamina) and ForeverDB keeps some recipes under their old names, so the
-- names the client shows are checked too, for the item's own profession.
function ns.RecipeFor(it, name)
    if not it or not ns.recipes then return end
    if it.recipe then return it.recipe.id, it.recipe.name, it.recipe.prof end
    local names = {}
    for _, n in pairs({ name or false, it.n or false }) do
        if n then
            names[#names + 1] = n
            names[#names + 1] = (n:gsub("Intellect$", "Mana"))
            names[#names + 1] = (n:gsub("Stamina$", "Health"))
        end
    end
    local function Hit(r, shown)
        it.recipe = { id = r.id, name = shown or r.n, prof = PROF_BY_SUB[r.sub] }
        return r.id, it.recipe.name, it.recipe.prof
    end
    for _, n in ipairs(names) do
        local r = n and ns.recipes[n]
        if r then return Hit(r, r.n:match("^[^:]+: ") .. (name or it.n)) end
    end
    local prof = Profession(it)
    local sub = prof and SUB_BY_PROF[prof]
    if sub then
        local wantName = name or it.n
        for _, r in ipairs(ns.recipeList or {}) do
            if r.sub == sub then
                local cn = ClientName(r.id)
                local makes = cn and cn:match("^[^:]+: (.+)$")
                if makes == wantName then return Hit(r, cn) end
            end
        end
    end
end

-- How to make an item, or nil when it isn't crafted:
-- { id, name, prof, lines, way } for a recipe item, { trainer = prof } otherwise.
local recipeCache = {}
function ns.RecipeInfo(it, name)
    if not it then return end
    if recipeCache[it] then return recipeCache[it] end
    local saved = CopyOf("rsrc", it.id)
    if saved then
        local res = { id = saved.id, name = (name and saved.prefix) and (saved.prefix .. name) or saved.name,
                      prof = saved.prof, lines = saved.lines, way = saved.way }
        recipeCache[it] = res
        return res
    end
    local D = DB()
    if not D then
        if Profession(it) and ns.fdbCopy then return { trainer = Profession(it) } end
        return
    end
    local id, rname, prof = ns.RecipeFor(it, name)
    local res
    if id then
        local lines, way = SourcesOf(D, id)
        if #lines == 0 then lines = { { "No known source for the recipe.", "OFF" } } end
        res = { id = id, name = rname, prof = prof, lines = lines, way = way }
        recipeCache[it] = res
    elseif Profession(it) then
        -- Not cached: the client may still be loading recipe names.
        res = { trainer = Profession(it) }
    end
    return res
end

-- ---------------------------------------------------------------------------
-- Items
-- ---------------------------------------------------------------------------
-- { lines = { { text, kind }, ... }, way = { map, x, y, title } or nil }
local cache = {}
function ns.Sources(it)
    if not it then return end
    if cache[it] then return cache[it] end
    local saved = CopyOf("src", it.id)
    if saved then
        cache[it] = { lines = saved.lines, way = saved.way }
        return cache[it]
    end
    local D = DB()
    if not D and not ns.fdbCopy then
        return { lines = { { "Install ForeverDB to see where this comes from.", "OFF" } } }
    end
    local lines, way = {}, nil
    if D and it.kind ~= "spell" then lines, way = SourcesOf(D, it.id) end
    if #lines == 0 then
        local prof = Profession(it)
        lines = { { prof and ("Crafted by " .. prof .. ": buy it on the AH, or post an LF.")
            or "No known vendor or drop: try the AH, or post an LF.", "OFF" } }
    end
    cache[it] = { lines = lines, way = way }
    return cache[it]
end

local function Waypoint(way)
    local tt = _G.TomTom
    if way and tt and tt.AddWaypoint then
        pcall(tt.AddWaypoint, tt, way.map, way.x, way.y, { title = way.title, from = "BuffShop" })
        print(("   TomTom waypoint: %s (%.1f, %.1f)"):format(way.title, way.x * 100, way.y * 100))
    end
end

-- Prints where an item comes from, and points TomTom at the first place found.
function ns.PrintSources(it, name)
    local s = ns.Sources(it)
    if not s then return end
    ns.Print("where to get " .. (name or it.n) .. ":")
    for _, l in ipairs(s.lines) do print("   " .. l[1]) end
    Waypoint(s.way)
end

-- Same for the item's recipe.
function ns.PrintRecipe(it, name)
    local r = ns.RecipeInfo(it, name)
    if not r then ns.Print((name or it.n) .. " isn't crafted.") return end
    if r.trainer then
        ns.Print(("%s: no recipe item known, so %s trainers most likely teach it."):format(name or it.n, r.trainer))
        return
    end
    ns.Print(("where to get %s (%s):"):format(r.name, r.prof or "recipe"))
    for _, l in ipairs(r.lines) do print("   " .. l[1]) end
    Waypoint(r.way)
end

-- Searches the Auction House for the item's recipe.
function ns.SearchRecipe(it, name)
    local r = ns.RecipeInfo(it, name)
    if not (r and r.id) then return false, "there's no recipe item for it" end
    return ns.SearchItems({ r.id }, { r.name })
end

-- ---------------------------------------------------------------------------
-- BuffShop's copy of ForeverDB: where each item, and each item's recipe,
-- comes from, worked out once while ForeverDB is loaded.
-- ---------------------------------------------------------------------------
function ns.BuildSourceCopy(D, items, recipes)
    local byMakes = {}
    for _, r in ipairs(recipes) do
        local cur = byMakes[r.makes]
        if not cur or (r.known and not cur.known) or (r.known == cur.known and r.id < cur.id) then byMakes[r.makes] = r end
    end
    local list, seen = {}, {}
    for _, t in ipairs(items) do list[#list + 1] = t; seen[t.id] = true end
    for _, it in ipairs(ns.items) do
        if it.kind ~= "spell" and not seen[it.id] then list[#list + 1] = it; seen[it.id] = true end
    end
    -- DIY heirloom base items (vendor gear): where to buy them.
    for _, id in ipairs(ns.HeirloomBases and ns.HeirloomBases() or {}) do
        if not seen[id] then
            local rec = D.item[id]
            list[#list + 1] = { id = id, n = type(rec) == "table" and rec[1] or "" }
            seen[id] = true
        end
    end

    local src, rsrc = {}, {}
    for _, it in ipairs(list) do
        local lines, way = SourcesOf(D, it.id)
        if #lines > 0 then src[it.id] = { lines = lines, way = way } end
        local r
        for _, n in ipairs({ it.n, (it.n:gsub("Intellect$", "Mana")), (it.n:gsub("Stamina$", "Health")) }) do
            r = r or byMakes[n]
        end
        if r then
            local rl, rway = SourcesOf(D, r.id)
            if #rl == 0 then rl = { { "No known source for the recipe.", "OFF" } } end
            local prefix = r.n:match("^[^:]+: ") or ""
            rsrc[it.id] = { id = r.id, name = prefix .. it.n, prefix = prefix, prof = PROF_BY_SUB[r.sub], lines = rl, way = rway }
        end
    end
    return src, rsrc
end

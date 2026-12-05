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

local function DB()
    if ns.LoadForeverDB then ns.LoadForeverDB() end
    local D = _G.ForeverDB
    if type(D) == "table" and type(D.item) == "table" then return D end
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

-- Pairs { id, chance, id, chance, ... } as a list sorted by chance, zeros dropped.
local function Ranked(list)
    local out = {}
    if type(list) ~= "table" then return out end
    for i = 1, #list - 1, 2 do
        local id, ch = list[i], tonumber(list[i + 1]) or 0
        if type(id) == "number" and ch > 0 then out[#out + 1] = { id = id, chance = ch } end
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

    local drops = Ranked(D.drop and D.drop[id])
    for i = 1, math.min(MAX_DROPS, #drops) do
        local d = drops[i]
        local zone = Where(d.id)
        Add(("Drops from %s%s · %s"):format(NpcName(D, d.id), zone and (" (" .. zone .. ")") or "", Pct(d.chance)), "VALUE")
    end
    if #drops > MAX_DROPS then Add(("…and %d more mobs"):format(#drops - MAX_DROPS), "VALUE") end

    local objs = Ranked(D.odrop and D.odrop[id])
    for i = 1, math.min(MAX_OTHER, #objs) do
        local o = D.obj and D.obj[objs[i].id]
        Add(("Found in %s · %s"):format(type(o) == "table" and o[1] or "an object", Pct(objs[i].chance)), "VALUE")
    end

    local boxes = Ranked(D.idrop and D.idrop[id])
    for i = 1, math.min(MAX_OTHER, #boxes) do
        local b = D.item[boxes[i].id]
        Add(("Inside %s · %s"):format(type(b) == "table" and b[1] or ("item " .. boxes[i].id), Pct(boxes[i].chance)), "VALUE")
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

-- { lines = { { text, kind }, ... }, way = { map, x, y, title } or nil, formula = id or nil }
local cache = {}
function ns.Sources(it)
    if not it then return end
    if cache[it] then return cache[it] end
    local D = DB()
    local res
    if not D then
        res = { lines = { { "Install ForeverDB to see where this comes from.", "OFF" } } }
    elseif it.c == "enchant" then
        local fid, fname = ns.FormulaFor(it)
        if fid then
            local lines, way = SourcesOf(D, fid)
            table.insert(lines, 1, { fname, "LABEL" })
            if #lines == 1 then lines[2] = { "No known source for the formula.", "OFF" } end
            res = { lines = lines, way = way, formula = fid }
        else
            res = { lines = {
                { "No formula item: Enchanting trainers teach it.", "LABEL" },
                { "Ask an enchanter to put it on, or to make the scroll.", "OFF" },
            } }
        end
    else
        local lines, way = SourcesOf(D, it.id)
        if #lines == 0 then lines = { { "Not sold or dropped anywhere known: it's crafted. Try the AH, or post an LF.", "OFF" } } end
        res = { lines = lines, way = way }
    end
    -- Formula names from the client can arrive later: don't keep a miss.
    if not (it.c == "enchant" and not res.formula) then cache[it] = res end
    return res
end

-- Prints where an item comes from, and points TomTom at the first place found.
function ns.PrintSources(it, name)
    local s = ns.Sources(it)
    if not s then return end
    ns.Print("where to get " .. (name or it.n) .. ":")
    for _, l in ipairs(s.lines) do print("   " .. l[1]) end
    local tt = _G.TomTom
    if s.way and tt and tt.AddWaypoint then
        pcall(tt.AddWaypoint, tt, s.way.map, s.way.x, s.way.y, { title = s.way.title, from = "BuffShop" })
        print(("   TomTom waypoint: %s (%.1f, %.1f)"):format(s.way.title, s.way.x * 100, s.way.y * 100))
    end
end

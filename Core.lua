local ADDON, ns = ...

local GetItemInfo   = (C_Item and C_Item.GetItemInfo) or GetItemInfo
local GetItemCount  = (C_Item and C_Item.GetItemCount) or GetItemCount
local GetItemSpell  = (C_Item and C_Item.GetItemSpell) or GetItemSpell
local GetSpellDesc  = (C_Spell and C_Spell.GetSpellDescription) or GetSpellDescription
local GetSpellLink  = (C_Spell and C_Spell.GetSpellLink) or GetSpellLink
local function SpellInfo(id)
    if GetSpellInfo then
        local name, _, icon = GetSpellInfo(id)
        return name, icon
    end
    local t = C_Spell and C_Spell.GetSpellInfo and C_Spell.GetSpellInfo(id)
    if t then return t.name, t.iconID end
end

ns.isEnglish = (GetLocale() or "enUS"):sub(1, 2) == "en"
-- Items and spells can share numeric IDs, so caches use ns.Key().
function ns.Key(it) return it.kind == "spell" and ("s" .. it.id) or it.id end
ns.byId = {}   -- items only (merchant scans, item-info events)
local function Index(it) if it.kind ~= "spell" then ns.byId[it.id] = it end end
for _, it in ipairs(ns.items) do Index(it) end
function ns.AddItem(it)
    ns.items[#ns.items + 1] = it
    Index(it)
end
ns.merchantItems = {}
ns.cache = {}

local requestedAt, effectCache = {}, {}

function ns.Print(msg)
    DEFAULT_CHAT_FRAME:AddMessage("|cff33ccffBuffShop|r: " .. msg)
end

-- ---------------------------------------------------------------------------
-- View state: class / level / role being browsed (defaults to this character)
-- ---------------------------------------------------------------------------
ns.view = {}

function ns.PlayerClass()
    local _, class = UnitClass("player")
    return class
end

-- ---------------------------------------------------------------------------
-- Talent spec, read from the points in each of the class's talent groups
-- (C_Traits: one tree per class, the three specs are its display groups).
-- -> { index = 1..3, name = "Affliction", points = n } or nil
-- ---------------------------------------------------------------------------
local specCache

local function safe(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, a = pcall(fn, ...)
    if ok then return a end
end

local function SpecIndex(class, name, position)
    local names = ns.SPEC_NAMES[class]
    if names and type(name) == "string" then
        for i, n in ipairs(names) do
            if name:sub(1, #n) == n then return i end
        end
    end
    return position
end

function ns.InvalidateSpec() specCache = nil end

function ns.PlayerSpec()
    if specCache ~= nil then return specCache or nil end
    specCache = false
    local C = C_Traits
    if type(C) ~= "table" then return nil end
    local config
    local S = C_SpecializationInfo
    if type(S) == "table" then
        local group = safe(S.GetActiveSpecGroup) or 1
        config = safe(S.GetCombatConfigIDForSpecGroup, group)
    end
    if type(config) ~= "number" and type(C_ClassTalents) == "table" then
        config = safe(C_ClassTalents.GetActiveConfigID)
    end
    if type(config) ~= "number" then return nil end
    local info = safe(C.GetConfigInfo, config)
    if type(info) ~= "table" or type(info.treeIDs) ~= "table" then return nil end

    local class = ns.PlayerClass()
    local best
    for _, treeID in ipairs(info.treeIDs) do
        local groups = safe(C.GetGroupDisplayInfoByTreeID, treeID)
        if type(groups) == "table" and #groups > 0 then
            local list = {}
            for _, g in ipairs(groups) do list[#list + 1] = g end
            table.sort(list, function(a, b) return (a.orderIndex or 0) < (b.orderIndex or 0) end)
            local byGroup = {}
            for pos, g in ipairs(list) do
                byGroup[g.groupID] = { name = g.displayName, index = SpecIndex(class, g.displayName, pos), points = 0 }
            end
            for _, nodeID in ipairs(safe(C.GetTreeNodes, treeID) or {}) do
                local n = safe(C.GetNodeInfo, config, nodeID)
                if type(n) == "table" and type(n.groupIDs) == "table" then
                    for _, gid in ipairs(n.groupIDs) do
                        local t = byGroup[gid]
                        if t then
                            t.points = t.points + (tonumber(n.ranksPurchased) or 0)
                            break
                        end
                    end
                end
            end
            for _, t in pairs(byGroup) do
                if t.points > 0 and (not best or t.points > best.points) then best = t end
            end
        end
    end
    specCache = best or false
    return best
end

function ns.SpecInfo(class, spec)
    local list = ns.SPECS[class]
    return list and list[spec] or { name = "?", role = ns.CLASS_DEFAULT_ROLE[class] or "str" }
end

-- Your detected spec (or your last pick), else the class's usual one.
function ns.DefaultSpecFor(class)
    if class == ns.PlayerClass() and BuffShopCharDB then
        local spec = ns.PlayerSpec()
        if spec then
            local pick = BuffShopCharDB.specPick and BuffShopCharDB.specPick[spec.index]
            return pick or spec.index
        end
        if BuffShopCharDB.spec then return BuffShopCharDB.spec end
    end
    return ns.DEFAULT_SPEC[class] or 1
end

function ns.DefaultRoleFor(class)
    return ns.SpecInfo(class, ns.DefaultSpecFor(class)).role
end

function ns.ResetView()
    local class = ns.PlayerClass()
    ns.view.class = ns.SPECS[class] and class or "WARRIOR"
    ns.view.level = UnitLevel("player") or 1
    ns.view.spec  = ns.DefaultSpecFor(ns.view.class)
    ns.view.role  = ns.SpecInfo(ns.view.class, ns.view.spec).role
end

function ns.IsOwnView()
    return ns.view.class == ns.PlayerClass() and ns.view.level == UnitLevel("player")
        and ns.view.spec == ns.DefaultSpecFor(ns.view.class)
end

function ns.SetClass(class)
    ns.view.class = class
    ns.view.spec = ns.DefaultSpecFor(class)
    ns.view.role = ns.SpecInfo(class, ns.view.spec).role
    ns.QueueRefresh()
end

function ns.SetLevel(level)
    level = tonumber(level)
    if not level then return end
    ns.view.level = math.max(1, math.min(60, math.floor(level)))
    ns.QueueRefresh()
end

-- Picking a spec for your own class is remembered: against the talent tree
-- you're in (Cat vs Bear), or outright before you have talents.
function ns.SetSpec(spec)
    ns.view.spec = spec
    ns.view.role = ns.SpecInfo(ns.view.class, spec).role
    if ns.view.class == ns.PlayerClass() then
        local detected = ns.PlayerSpec()
        local info = ns.SpecInfo(ns.view.class, spec)
        if detected and (info.tree or spec) == detected.index then
            BuffShopCharDB.specPick = BuffShopCharDB.specPick or {}
            BuffShopCharDB.specPick[detected.index] = spec
        elseif not detected then
            BuffShopCharDB.spec = spec
        end
    end
    ns.QueueRefresh()
end

function ns.ClassName(class)
    local names = LOCALIZED_CLASS_NAMES_MALE
    return (names and names[class]) or (class:sub(1, 1) .. class:sub(2):lower())
end

-- ---------------------------------------------------------------------------
-- Item data from the client
-- ---------------------------------------------------------------------------
local pendingTimer = false

function ns.ItemState(it)
    local key = ns.Key(it)
    local c = ns.cache[key]
    if c then return c end
    if it.kind == "spell" then
        local name, icon = SpellInfo(it.id)
        if not name then return "missing" end
        local st = { name = name, icon = icon, quality = 1, req = it.l or 1, spell = true,
                     link = GetSpellLink and GetSpellLink(it.id) or nil }
        if ns.isEnglish and it.n and name ~= it.n then st.bad = true end
        ns.cache[key] = st
        return st
    end
    local name, link, quality, _, minLevel, _, _, _, _, icon = GetItemInfo(it.id)
    if not name then
        local t = requestedAt[it.id]
        if not t then
            requestedAt[it.id] = GetTime()
            if C_Item and C_Item.RequestLoadItemDataByID then C_Item.RequestLoadItemDataByID(it.id) end
            return "pending"
        end
        if GetTime() - t > 8 then return "missing" end
        return "pending"
    end
    local st = {
        name = name, link = link, quality = quality or 1, icon = icon,
        req = math.max(tonumber(minLevel) or it.l or 1, it.avail or 0, 1),
    }
    if ns.isEnglish and it.n and name ~= it.n then st.bad = true end
    ns.cache[key] = st
    return st
end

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

function ns.Owned(it)
    if it.kind == "spell" then return 0, 0 end
    local id = it.id
    local bags = GetItemCount(id) or 0
    local all = GetItemCount(id, true) or bags
    return bags, all - bags
end

function ns.SourceText(it)
    if it.kind ~= "spell" and ns.merchantItems[it.id] then return "|cff20ff20Sold here|r" end
    local v = it.kind ~= "spell" and BuffShopDB.vendors[it.id]
    if v then
        for npc, zone in pairs(v) do return "Vendor: " .. npc, npc, zone end
    end
    local s = ns.SOURCES[it.src] or ""
    if it.where then s = s .. " · " .. it.where end
    return s
end

function ns.AHPrice(id)
    if Auctionator and Auctionator.API and Auctionator.API.v1 and Auctionator.API.v1.GetAuctionPriceByItemID then
        local ok, price = pcall(Auctionator.API.v1.GetAuctionPriceByItemID, ADDON, id)
        if ok then return price end
    end
end

-- ---------------------------------------------------------------------------
-- The list
-- ---------------------------------------------------------------------------
-- ---------------------------------------------------------------------------
-- Profiles (per character): each has its own Stats choices per spec and its
-- own Show choices. Starts with Solo and Dungeon.
-- ---------------------------------------------------------------------------
local function NewProfileTable(base)
    local hide = {}
    for k, v in pairs((ns.PROFILE_BASES[base] or ns.PROFILE_BASES.dungeon).hide) do hide[k] = v or nil end
    return { base = base, specOff = {}, hiddenTypes = hide }
end

function ns.Profile()
    local c = BuffShopCharDB
    if type(c.profiles) ~= "table" or not next(c.profiles) then
        c.profiles = { Solo = NewProfileTable("solo"), Dungeon = NewProfileTable("dungeon") }
        c.profile = "Solo"
        c.specOff, c.hiddenTypes = nil, nil   -- settings from before profiles
    end
    if not c.profiles[c.profile or ""] then
        c.profile = c.profiles.Solo and "Solo" or next(c.profiles)
    end
    return c.profiles[c.profile], c.profile
end

function ns.ProfileNames()
    local list = {}
    for name in pairs(BuffShopCharDB.profiles or {}) do list[#list + 1] = name end
    table.sort(list)
    return list
end

function ns.SetProfile(name)
    ns.Profile()
    if not BuffShopCharDB.profiles[name] then return false end
    BuffShopCharDB.profile = name
    ns.QueueRefresh()
    return true
end

local function deepcopy(t)
    if type(t) ~= "table" then return t end
    local out = {}
    for k, v in pairs(t) do out[k] = deepcopy(v) end
    return out
end

-- A new profile copies the current one's choices.
function ns.NewProfile(name)
    name = name and name:gsub("^%s+", ""):gsub("%s+$", "")
    if not name or name == "" then return false, "a name is needed" end
    local cur = ns.Profile()
    if BuffShopCharDB.profiles[name] then return false, "that name is taken" end
    BuffShopCharDB.profiles[name] = deepcopy(cur)
    BuffShopCharDB.profile = name
    ns.QueueRefresh()
    return true
end

function ns.DeleteProfile(name)
    ns.Profile()
    if not BuffShopCharDB.profiles[name] then return false, "no such profile" end
    if #ns.ProfileNames() < 2 then return false, "it's your only profile" end
    BuffShopCharDB.profiles[name] = nil
    ns.Profile()
    ns.QueueRefresh()
    return true
end

-- Stats switched off, per profile and spec. Starts from the role's
-- defaults, the spec's changes, then the profile's (Solo turns Stamina on).
function ns.OffStats(class, spec)
    local prof = ns.Profile()
    prof.specOff = prof.specOff or {}
    local key = class .. ":" .. spec
    local off = prof.specOff[key]
    if not off then
        off = {}
        local role = ns.SpecInfo(class, spec).role
        for k, v in pairs(ns.DEFAULT_OFF[role] or {}) do off[k] = v end
        local specOff = ns.SPEC_OFF[class] and ns.SPEC_OFF[class][spec]
        for k, v in pairs(specOff or {}) do off[k] = v or nil end
        local base = ns.PROFILE_BASES[prof.base] or ns.PROFILE_BASES.dungeon
        for k, v in pairs(base.stats) do off[k] = v or nil end
        prof.specOff[key] = off
    end
    return off
end

-- Item types hidden with the Show dropdown, per profile.
function ns.HiddenTypes()
    local prof = ns.Profile()
    prof.hiddenTypes = prof.hiddenTypes or {}
    return prof.hiddenTypes
end

function ns.ToggleType(key)
    local h = ns.HiddenTypes()
    h[key] = not h[key] or nil
    ns.QueueRefresh()
end

function ns.ViewOff() return ns.OffStats(ns.view.class, ns.view.spec) end

function ns.ToggleStat(stat)
    local off = ns.ViewOff()
    off[stat] = not off[stat] or nil
    ns.QueueRefresh()
end

-- The role's stats, biggest weight first: { key, ... }
function ns.RoleStats(roleKey)
    local role = ns.Weights(roleKey, ns.view.class)
    local list = {}
    for k in pairs(role.w) do list[#list + 1] = k end
    table.sort(list, function(a, b)
        if role.w[a] ~= role.w[b] then return role.w[a] > role.w[b] end
        return a < b
    end)
    return list
end

-- XP comes on every Forever food, so it only counts for an item that gives
-- nothing else: an Agility steak isn't a healer's food just because of its XP.
local BONUS_ONLY = { xp = true }
function ns.Score(it, role, off)
    local best, other = 0, false
    local tags = ns.Tags(it) or {}
    for _, k in ipairs(tags) do
        if not BONUS_ONLY[k] then other = true end
    end
    for _, k in ipairs(tags) do
        if not (other and BONUS_ONLY[k]) then
            local w = (off and off[k]) and 0 or (role.w[k] or 0)
            if w > best then best = w end
        end
    end
    if it.custom and best < 0.5 then best = 0.5 end  -- items you added always show
    return best
end

-- Returns sections = { {title=, rows={ {it=, st=, score=, upcoming=} } } }, info
function ns.Compute()
    local view = ns.view
    local role = ns.Weights(view.role, view.class)
    local off = ns.ViewOff()
    local level, class = view.level, view.class
    local info = { pending = 0, hidden = 0 }

    local hidden = ns.HiddenTypes()
    local lines = {}   -- [cat][line] = { candidates }
    local function add(it, st, score)
        local line = ns.Line(it)
        lines[it.c] = lines[it.c] or {}
        lines[it.c][line] = lines[it.c][line] or {}
        table.insert(lines[it.c][line], { it = it, st = st, score = score })
    end
    for _, it in ipairs(ns.items) do
        if not hidden[it.c] and (not it.classes or it.classes[class]) then
            if it.auto then
                -- From ForeverDB: only look at what's near your level (each
                -- one asks the client for its data).
                if math.max(it.l or 1, it.avail or 0) <= level + 5 then
                    local st = ns.ItemState(it)
                    if st == "pending" then
                        info.pending = info.pending + 1
                    elseif type(st) == "table" and not st.bad then
                        if not ns.Tags(it) then
                            info.pending = info.pending + 1
                        else
                            local score = ns.Score(it, role, off)
                            if score > 0 then add(it, st, score) end
                        end
                    end
                end
            else
                local score = ns.Score(it, role, off)
                if score > 0 then
                    local st = ns.ItemState(it)
                    if st == "pending" then
                        info.pending = info.pending + 1
                    elseif st == "missing" or st.bad then
                        info.hidden = info.hidden + 1
                    else
                        add(it, st, score)
                    end
                end
            end
        end
    end

    local sections = {}
    for _, cat in ipairs(ns.CATEGORIES) do
      if not hidden[cat.key] then
        local rows = {}
        for _, cands in pairs(lines[cat.key] or {}) do
            local bestReq = 0
            for _, r in ipairs(cands) do
                if r.st.req <= level and r.st.req > bestReq then bestReq = r.st.req end
            end
            -- Same buff at the same level (five 25-level Sta/Spi foods): keep the
            -- cheapest known one and list the others in its tooltip.
            local keep
            if BuffShopDB.bestOnly then
                local ties = {}
                for _, r in ipairs(cands) do
                    r.alts = nil
                    if r.st.req == bestReq then ties[#ties + 1] = r end
                end
                if #ties > 1 then
                    local function cost(r) return (ns.Price and not r.st.spell and ns.Price(r.it.id)) or math.huge end
                    table.sort(ties, function(a, b)
                        local ca, cb = cost(a), cost(b)
                        if ca ~= cb then return ca < cb end
                        return a.st.name < b.st.name
                    end)
                    keep = ties[1]
                    keep.alts = {}
                    for i = 2, #ties do keep.alts[#keep.alts + 1] = ties[i].st.name end
                end
            end
            local upSeen = {}
            table.sort(cands, function(a, b)
                local function cost(r) return (ns.Price and not r.st.spell and ns.Price(r.it.id)) or math.huge end
                local ca, cb = cost(a), cost(b)
                if ca ~= cb then return ca < cb end
                return a.st.name < b.st.name
            end)
            for _, r in ipairs(cands) do
                local req = r.st.req
                if req <= level then
                    if not BuffShopDB.bestOnly or (req == bestReq and (not keep or r == keep)) then rows[#rows + 1] = r end
                elseif BuffShopDB.upcoming and req <= level + 5 then
                    -- One upcoming row per level on a line (same buff, same level).
                    if not BuffShopDB.bestOnly or not upSeen[req] then
                        upSeen[req] = true
                        r.upcoming = true
                        rows[#rows + 1] = r
                    end
                end
            end
        end
        table.sort(rows, function(a, b)
            if (a.upcoming or false) ~= (b.upcoming or false) then return not a.upcoming end
            if a.score ~= b.score then return a.score > b.score end
            local la, lb = ns.Line(a.it), ns.Line(b.it)
            if la ~= lb then return la < lb end
            if a.st.req ~= b.st.req then return a.st.req > b.st.req end
            return a.st.name < b.st.name
        end)
        if #rows > 0 then sections[#sections + 1] = { key = cat.key, title = cat.title, rows = rows } end
      end
    end

    if info.pending > 0 and not pendingTimer then
        pendingTimer = true
        C_Timer.After(9, function() pendingTimer = false; ns.QueueRefresh() end)
    end
    return sections, info
end

-- ---------------------------------------------------------------------------
-- Refresh throttle
-- ---------------------------------------------------------------------------
local queued = false
function ns.QueueRefresh()
    if queued then return end
    queued = true
    C_Timer.After(0.2, function()
        queued = false
        if ns.RefreshUI then ns.RefreshUI() end
    end)
end

-- ---------------------------------------------------------------------------
-- "LF {item}" messages for things you can't buy or make
-- ---------------------------------------------------------------------------
ns.LF_CHANNELS = { "General", "Trade", "LookingForGroup", "SAY", "YELL", "GUILD", "PARTY" }
local LF_COOLDOWN = 15
local lastLF = -LF_COOLDOWN

-- Rows that get the LF button: enchanter services and quest/rep-only items.
function ns.WantsLF(it)
    return it.kind == "spell" or it.src == "quest" or it.src == "rep"
end

function ns.LFText(r)
    local tpl = BuffShopDB.lfTemplate or "LF {item}"
    local item = r.st.link or r.st.name
    local msg = tpl:gsub("{item}", function() return item end)
                   :gsub("{name}", function() return r.st.name end)
                   :gsub("{level}", function() return tostring(r.st.req) end)
    return msg
end

local function FindChannel(prefix)
    prefix = prefix:lower()
    local list = { GetChannelList() }
    for i = 1, #list do
        if type(list[i]) == "number" and type(list[i + 1]) == "string"
            and list[i + 1]:lower():sub(1, #prefix) == prefix then
            return list[i]
        end
    end
    local id = GetChannelName(prefix)
    if id and id > 0 then return id end
end

-- Must run from a click (public channels need a hardware event).
function ns.SendLF(r)
    local now = GetTime()
    if now - lastLF < LF_COOLDOWN then
        ns.Print(("wait %d s before posting again."):format(math.ceil(LF_COOLDOWN - (now - lastLF))))
        return
    end
    local msg = ns.LFText(r)
    local chan = BuffShopDB.lfChannel or "General"
    local upper = chan:upper()
    if upper == "SAY" or upper == "YELL" or upper == "GUILD" or upper == "PARTY" then
        if upper == "GUILD" and not IsInGuild() then ns.Print("you're not in a guild.") return end
        if upper == "PARTY" and not IsInGroup() then ns.Print("you're not in a group.") return end
        SendChatMessage(msg, upper)
    else
        local id = FindChannel(chan)
        if not id then
            ns.Print(("you're not in a %s channel here. Change it at the bottom of the window."):format(chan))
            return
        end
        SendChatMessage(msg, "CHANNEL", nil, id)
    end
    lastLF = now
end

-- ---------------------------------------------------------------------------
-- Auction House / merchant
-- ---------------------------------------------------------------------------
-- DaylightMogul's public API (DaylightMogul.API, 1.8+), when Mogul runs the AH.
function ns.Mogul()
    local m = _G.DaylightMogul
    local api = type(m) == "table" and m.API
    if type(api) == "table" and type(api.Search) == "function" then return api end
end

-- Search one item (itemID) or a list of names. Returns true, or false + why.
-- Enchants are searched by their formula: pass the rows' items in its.
function ns.SearchItems(ids, names, its)
    ids, names = { unpack(ids) }, { unpack(names) }
    for i, it in ipairs(its or {}) do
        if it and it.c == "enchant" and ns.FormulaFor then
            local fid, fname = ns.FormulaFor(it, names[i])
            ids[i], names[i] = fid or false, fname
        end
    end
    local mogul = ns.Mogul()
    if mogul then
        local what
        if #ids == 1 then
            what = ids[1] or names[1]
        else
            local parts = {}
            for _, n in ipairs(names) do parts[#parts + 1] = n .. "/exact" end
            what = table.concat(parts, ";")
        end
        local ok, why = mogul.Search(what)
        if ok then return true end
        if why then return false, why end
        -- No reason given: Mogul's Search page may not have been ready the
        -- moment it was switched to. Try once more shortly, by exact name.
        local retry = (#names == 1) and (names[1] .. "/exact") or what
        C_Timer.After(0.4, function()
            local ok2, why2 = mogul.Search(retry)
            if not ok2 then
                ns.Print("Mogul refused the search twice without saying why" .. (why2 and (" (" .. why2 .. ")") or "")
                    .. ". If Mogul shows an error report, that's the cause on its side.")
            end
        end)
        return true
    end
    if #names == 1 then
        if ns.SearchAH(names[1]) then return true end
        return false, "open the Auction House first"
    end
    return false, "searching a whole list needs DaylightMogul"
end

function ns.SearchAH(name)
    if AuctionFrame and AuctionFrame:IsShown() and BrowseName then
        if AuctionFrameTab1 and PanelTemplates_GetSelectedTab and PanelTemplates_GetSelectedTab(AuctionFrame) ~= 1 then
            AuctionFrameTab1:Click()
        end
        BrowseName:SetText(name)
        if AuctionFrameBrowse_Search then AuctionFrameBrowse_Search() end
        return true
    end
    if AuctionHouseFrame and AuctionHouseFrame:IsShown() and AuctionHouseFrame.SearchBar then
        local bar = AuctionHouseFrame.SearchBar
        if bar.SearchBox then bar.SearchBox:SetText(name) end
        -- Daylight UI's Auction House picks the name up from this box and searches it on Buy.
        local dl = _G.DaylightUIAuctionHouse
        if not (dl and dl:IsShown()) and bar.StartSearch then pcall(bar.StartSearch, bar) end
        return true
    end
    return false
end

function ns.IsAHOpen()
    if ns.ahOpen then return true end
    local dl = _G.DaylightUIAuctionHouse
    if dl and dl:IsShown() then return true end
    return (AuctionFrame and AuctionFrame:IsShown()) or (AuctionHouseFrame and AuctionHouseFrame:IsShown())
end

local function ScanMerchant()
    wipe(ns.merchantItems)
    local npc = UnitName("npc") or "Vendor"
    local zone = (GetMinimapZoneText and GetMinimapZoneText()) or GetZoneText() or ""
    local role = ns.Weights(ns.DefaultRoleFor(ns.PlayerClass()), ns.PlayerClass())
    local level, class = UnitLevel("player"), ns.PlayerClass()
    local hits = {}
    for i = 1, (GetMerchantNumItems() or 0) do
        local link = GetMerchantItemLink(i)
        local id = link and tonumber(link:match("item:(%d+)"))
        local it = id and ns.byId[id]
        if it then
            ns.merchantItems[id] = true
            BuffShopDB.vendors[id] = BuffShopDB.vendors[id] or {}
            BuffShopDB.vendors[id][npc] = zone
            local st = ns.ItemState(it)
            if type(st) == "table" and not st.bad and st.req <= level and ns.Score(it, role, ns.OffStats(class, ns.DefaultSpecFor(class))) > 0
                and (not it.classes or it.classes[class]) then
                hits[#hits + 1] = link
            end
        end
    end
    if #hits > 0 then
        ns.Print(npc .. " sells buffs for you: " .. table.concat(hits, " "))
    end
    ns.QueueRefresh()
end

-- ---------------------------------------------------------------------------
-- Audit: which catalogue items exist in this client
-- ---------------------------------------------------------------------------
-- ---------------------------------------------------------------------------
-- Custom items: /bshop add <itemID or link> [category] [stat]
-- ---------------------------------------------------------------------------
local function AddCustom(id, c)
    local it = { id = id, c = c.c, s = { c.s }, line = "custom" .. id, src = "custom", l = 1, custom = true }
    ns.items[#ns.items + 1] = it
    Index(it)
end

local function LoadCustom()
    for id, c in pairs(BuffShopDB.custom) do
        if not ns.byId[id] then AddCustom(id, c) end
    end
end

local CAT_KEYS = {}
for _, cat in ipairs(ns.CATEGORIES) do CAT_KEYS[cat.key] = true end

local function CmdAdd(rest)
    local id = tonumber(rest:match("item:(%d+)") or rest:match("^(%d+)"))
    local tail = rest:gsub("|c.-|h|r", ""):gsub("^%d+", "")
    local cat, stat = tail:match("^%s*(%S*)%s*(%S*)")
    cat = (cat and cat ~= "") and cat:lower() or "custom"
    stat = (stat and stat ~= "") and stat:lower() or "sta"
    if not id or not CAT_KEYS[cat] or not ns.STAT_LABELS[stat] then
        local stats = {}
        for k in pairs(ns.STAT_LABELS) do stats[#stats + 1] = k end
        table.sort(stats)
        ns.Print("usage: /bshop add <itemID or shift-clicked link> [category] [stat]")
        ns.Print("categories: flask elixir food drink scroll weapon gear enchant special custom")
        ns.Print("stats: " .. table.concat(stats, " "))
        return
    end
    if ns.byId[id] and not ns.byId[id].custom then
        ns.Print("that item is already in the list.")
        return
    end
    BuffShopDB.custom[id] = { c = cat, s = stat }
    for i = #ns.items, 1, -1 do
        if ns.items[i].custom and ns.items[i].id == id then table.remove(ns.items, i) end
    end
    AddCustom(id, BuffShopDB.custom[id])
    ns.Print(("added item %d (%s, %s)."):format(id, cat, ns.STAT_LABELS[stat]))
    ns.QueueRefresh()
end

local function CmdRemove(rest)
    local id = tonumber(rest:match("item:(%d+)") or rest:match("^(%d+)"))
    if not id or not BuffShopDB.custom[id] then ns.Print("not one of your added items.") return end
    BuffShopDB.custom[id] = nil
    for i = #ns.items, 1, -1 do
        if ns.items[i].custom and ns.items[i].id == id then table.remove(ns.items, i) end
    end
    ns.byId[id] = nil
    ns.Print(("removed item %d."):format(id))
    ns.QueueRefresh()
end

local function Audit()
    for _, it in ipairs(ns.items) do
      if not it.auto then
        ns.cache[ns.Key(it)] = nil
        if it.kind ~= "spell" then
            requestedAt[it.id] = nil
            GetItemInfo(it.id)
            if C_Item and C_Item.RequestLoadItemDataByID then C_Item.RequestLoadItemDataByID(it.id) end
        end
      end
    end
    ns.Print("checking BuffShop's built-in items against the client…")
    C_Timer.After(5, function()
        local ok, bad, missing = 0, {}, {}
        for _, it in ipairs(ns.items) do
          if not it.auto then
            local name
            if it.kind == "spell" then name = SpellInfo(it.id) else name = GetItemInfo(it.id) end
            local what = it.kind == "spell" and "spell " or ""
            if not name then
                missing[#missing + 1] = ("%s (%s%d)"):format(it.n or "?", what, it.id)
            elseif ns.isEnglish and it.n and name ~= it.n then
                bad[#bad + 1] = ("%s%d: expected %s, client says %s"):format(what, it.id, it.n, name)
            else
                ok = ok + 1
            end
          end
        end
        ns.Print(("%d OK, %d name mismatches, %d not found."):format(ok, #bad, #missing))
        for _, s in ipairs(bad) do ns.Print("|cffff8080mismatch|r " .. s) end
        for _, s in ipairs(missing) do ns.Print("|cffffcc00missing|r " .. s) end
        if not ns.isEnglish then ns.Print("Non-English client: name check skipped.") end
        ns.QueueRefresh()
    end)
end

-- ---------------------------------------------------------------------------
-- Settings reset. Bumping CONFIG_VERSION resets everyone once when they log
-- in; /bshop defaults does it on demand. Learned vendors and items you added
-- with /bshop add are kept.
-- ---------------------------------------------------------------------------
local CONFIG_VERSION = 3

function ns.ResetSettings(global)
    if global then
        local keep = { vendors = BuffShopDB.vendors or {}, custom = BuffShopDB.custom or {},
                       rule = BuffShopDB.elixirRule, learned = BuffShopDB.elixirRuleLearned }
        wipe(BuffShopDB)
        BuffShopDB.vendors, BuffShopDB.custom = keep.vendors, keep.custom
        if keep.learned then BuffShopDB.elixirRule, BuffShopDB.elixirRuleLearned = keep.rule, true end
        BuffShopDB.bestOnly, BuffShopDB.upcoming, BuffShopDB.autoAH = true, true, true
        BuffShopDB.lfTemplate, BuffShopDB.lfChannel = "LF {item}", "General"
        BuffShopDB.configVersion = CONFIG_VERSION
    else
        wipe(BuffShopCharDB)
        BuffShopCharDB.configVersion = CONFIG_VERSION
    end
end

-- ---------------------------------------------------------------------------
-- Events
-- ---------------------------------------------------------------------------
local ev = CreateFrame("Frame")
ev:RegisterEvent("ADDON_LOADED")
ev:RegisterEvent("PLAYER_LOGIN")
ev:RegisterEvent("PLAYER_LEVEL_UP")
ev:RegisterEvent("BAG_UPDATE_DELAYED")
ev:RegisterEvent("GET_ITEM_INFO_RECEIVED")
ev:RegisterEvent("MERCHANT_SHOW")
ev:RegisterEvent("MERCHANT_CLOSED")
ev:RegisterEvent("AUCTION_HOUSE_SHOW")
ev:RegisterEvent("AUCTION_HOUSE_CLOSED")
pcall(ev.RegisterEvent, ev, "SPELL_DATA_LOAD_RESULT")
pcall(ev.RegisterUnitEvent, ev, "UNIT_AURA", "player")
pcall(ev.RegisterEvent, ev, "PLAYER_REGEN_ENABLED")
for _, e in ipairs({ "TRAIT_CONFIG_UPDATED", "PLAYER_TALENT_UPDATE", "ACTIVE_TALENT_GROUP_CHANGED", "CHARACTER_POINTS_CHANGED" }) do
    pcall(ev.RegisterEvent, ev, e)
end

ev:SetScript("OnEvent", function(_, event, arg1, arg2)
    if event == "ADDON_LOADED" and arg1 == ADDON then
        BuffShopDB = BuffShopDB or {}
        BuffShopDB.vendors = BuffShopDB.vendors or {}
        BuffShopDB.custom = BuffShopDB.custom or {}
        LoadCustom()
        if BuffShopDB.bestOnly == nil then BuffShopDB.bestOnly = true end
        if BuffShopDB.upcoming == nil then BuffShopDB.upcoming = true end
        if BuffShopDB.autoAH == nil then BuffShopDB.autoAH = true end
        BuffShopDB.lfTemplate = BuffShopDB.lfTemplate or "LF {item}"
        BuffShopDB.lfChannel = BuffShopDB.lfChannel or "General"
        BuffShopCharDB = BuffShopCharDB or {}
        if (BuffShopDB.configVersion or 0) < CONFIG_VERSION then ns.ResetSettings(true) end
        if (BuffShopCharDB.configVersion or 0) < CONFIG_VERSION then ns.ResetSettings(false) end
    elseif event == "PLAYER_LOGIN" then
        ns.ResetView()
        local mogul = ns.Mogul()
        if mogul and mogul.On then pcall(mogul.On, "PricesChanged", function() ns.QueueRefresh() end) end
    elseif event == "PLAYER_LEVEL_UP" then
        -- Follow the character if the view was on its previous level.
        if ns.view.class == ns.PlayerClass() and ns.view.level == (tonumber(arg1) or 0) - 1 then
            ns.view.level = tonumber(arg1)
        end
        ns.QueueRefresh()
    elseif event == "TRAIT_CONFIG_UPDATED" or event == "PLAYER_TALENT_UPDATE"
        or event == "ACTIVE_TALENT_GROUP_CHANGED" or event == "CHARACTER_POINTS_CHANGED" then
        local before = ns.PlayerSpec()
        ns.InvalidateSpec()
        local after = ns.PlayerSpec()
        if (before and before.index) ~= (after and after.index) and ns.view.class == ns.PlayerClass() then
            ns.view.spec = ns.DefaultSpecFor(ns.view.class)
            ns.view.role = ns.SpecInfo(ns.view.class, ns.view.spec).role
        end
        ns.QueueRefresh()
    elseif event == "UNIT_AURA" or event == "PLAYER_REGEN_ENABLED" then
        ns.QueueRefresh()
    elseif event == "SPELL_DATA_LOAD_RESULT" then
        ns.QueueRefresh()
    elseif event == "GET_ITEM_INFO_RECEIVED" then
        if ns.byId[arg1] then ns.QueueRefresh() end
    elseif event == "BAG_UPDATE_DELAYED" then
        ns.QueueRefresh()
    elseif event == "MERCHANT_SHOW" then
        ScanMerchant()
    elseif event == "MERCHANT_CLOSED" then
        wipe(ns.merchantItems)
        ns.QueueRefresh()
    elseif event == "AUCTION_HOUSE_SHOW" then
        ns.ahOpen = true
        if BuffShopDB.autoAH and ns.ShowDocked then ns.ShowDocked() end
        C_Timer.After(0.3, ns.QueueRefresh)
    elseif event == "AUCTION_HOUSE_CLOSED" then
        ns.ahOpen = false
        if ns.HideDocked then ns.HideDocked() end
        ns.QueueRefresh()
    end
end)

-- ---------------------------------------------------------------------------
-- Slash commands
-- ---------------------------------------------------------------------------
SLASH_BUFFSHOP1 = "/buffshop"
SLASH_BUFFSHOP2 = "/bshop"
SlashCmdList.BUFFSHOP = function(msg)
    local cmd, rest = (msg or ""):match("^(%S*)%s*(.-)$")
    cmd = (cmd or ""):lower()
    if cmd == "audit" then
        Audit()
    elseif cmd == "add" then
        CmdAdd(rest or "")
    elseif cmd == "remove" then
        CmdRemove(rest or "")
    elseif cmd == "lf" then
        if rest ~= "" then
            BuffShopDB.lfTemplate = rest:find("{item}") and rest or (rest .. " {item}")
            ns.QueueRefresh()
        end
        ns.Print("LF message: " .. BuffShopDB.lfTemplate .. " → " .. BuffShopDB.lfChannel)
    elseif cmd == "channel" and rest ~= "" then
        BuffShopDB.lfChannel = rest
        ns.QueueRefresh()
        ns.Print("LF channel: " .. rest)
    elseif cmd == "minimap" then
        if ns.ToggleMinimapButton then ns.ToggleMinimapButton() end
    elseif cmd == "ah" then
        BuffShopDB.autoAH = not BuffShopDB.autoAH
        ns.Print("open with the Auction House: " .. (BuffShopDB.autoAH and "on" or "off"))
    elseif cmd == "reset" then
        BuffShopDB.pos = nil
        ns.ResetView()
        if ns.ResetPosition then ns.ResetPosition() end
        ns.QueueRefresh()
    elseif cmd == "level" and tonumber(rest) then
        ns.SetLevel(rest)
        if ns.Show then ns.Show() end
    elseif cmd == "profile" then
        if rest == "" then
            local _, name = ns.Profile()
            ns.Print("profile: " .. name .. " (profiles: " .. table.concat(ns.ProfileNames(), ", ") .. ")")
        elseif ns.SetProfile(rest) then
            ns.Print("profile: " .. rest)
        else
            ns.Print("no profile called " .. rest .. ". Profiles: " .. table.concat(ns.ProfileNames(), ", "))
        end
    elseif cmd == "elixirs" then
        if rest == "one" or rest == "stat" then
            BuffShopDB.elixirRule, BuffShopDB.elixirRuleSet = rest, true
            ns.QueueRefresh()
        elseif rest == "auto" then
            BuffShopDB.elixirRule, BuffShopDB.elixirRuleSet = nil, nil
        end
        ns.Print("elixirs: " .. ((BuffShopDB.elixirRule == "one") and "one at a time" or "one per stat")
            .. (BuffShopDB.elixirRuleSet and " (set by you)" or BuffShopDB.elixirRuleLearned and " (learned from your buffs)" or " (default)")
            .. ". /bshop elixirs one|stat|auto")
    elseif cmd == "text" then
        local id = tonumber(rest:match("item:(%d+)") or rest:match("^(%d+)"))
        local it = id and (ns.byId[id] or { id = id })
        if not it then ns.Print("usage: /bshop text <shift-clicked item or item ID>") return end
        local d = ns.FullEffect(it)
        ns.Print(d and ("effect text: " .. d) or "no effect text loaded for that item yet: try again in a moment.")
        if d then ns.Print("reads as: " .. (ns.Concise(d) or "(nothing BuffShop understands)")) end
    elseif cmd == "defaults" then
        ns.ResetSettings(true)
        ns.ResetSettings(false)
        ns.ResetView()
        if ns.ResetPosition then ns.ResetPosition() end
        ns.QueueRefresh()
        ns.Print("settings back to defaults (vendors and your added items kept).")
    elseif cmd == "db" then
        BuffShopDB.useForeverDB = BuffShopDB.useForeverDB == false
        ns.Print("ForeverDB items: " .. (BuffShopDB.useForeverDB and "on" or "off") .. " (takes a /reload)")
    elseif cmd == "spec" then
        ns.InvalidateSpec()
        local spec = ns.PlayerSpec()
        if spec then
            ns.Print(("spec: %s (%d points)"):format(spec.name or ("tree " .. spec.index), spec.points))
        else
            ns.Print("couldn't read your talents (no points spent yet?).")
        end
    elseif cmd == "help" then
        ns.Print("/bshop – toggle window · /bshop level 40 · /bshop add <item> [category] [stat] · /bshop remove <item> · /bshop lf <message with {item}> · /bshop channel <name> · /bshop audit · /bshop profile <name> · /bshop text <item> · /bshop elixirs one|stat|auto · /bshop defaults · /bshop minimap (show/hide button) · /bshop ah (toggle auto-open at AH) · /bshop reset")
    else
        if ns.Toggle then ns.Toggle() end
    end
end

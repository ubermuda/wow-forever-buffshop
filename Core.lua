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
ns.watchIds = ns.watchIds or {}   -- other item IDs whose names show in the list
ns.cache = {}

local requestedAt = {}
function ns.ForgetItemRequest(id) requestedAt[id] = nil end
ns.SpellInfo = SpellInfo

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

-- ---------------------------------------------------------------------------
-- The list
-- ---------------------------------------------------------------------------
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
    -- One price lookup per item per refresh: the sorts below need values that
    -- don't change mid-sort, and each lookup asks up to three other addons.
    local prices = {}
    local function PriceOf(id)
        local p = prices[id]
        if p == nil then
            p = ns.Price and ns.Price(id) or false
            prices[id] = p
        end
        return p or nil
    end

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
                    local function cost(r) return (not r.st.spell and PriceOf(r.it.id)) or math.huge end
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
                local function cost(r) return (not r.st.spell and PriceOf(r.it.id)) or math.huge end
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
        -- DIY heirlooms: picked per slot, not from the item lines.
        if cat.key == "heirloom" and ns.HeirloomRows then rows = ns.HeirloomRows(view, info) end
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
-- Settings: one table of defaults, merged in at load, and numbered upgrade
-- steps for anything renamed or reshaped. A step runs once per account (or
-- character) and never changes after it ships; add a new one instead.
-- /bshop defaults resets on demand. Learned vendors, items added with
-- /bshop add and a learned elixir rule are always kept.
-- ---------------------------------------------------------------------------
local SCHEMA = 4

local DEFAULTS = {
    vendors = {}, custom = {},
    bestOnly = true, upcoming = true, autoAH = true,
    lfTemplate = "LF {item}", lfChannel = "General",
    vendorMarks = true,
}
local CHAR_DEFAULTS = {}

local function Merge(dst, src)
    for k, v in pairs(src) do
        if type(v) == "table" then
            if type(dst[k]) ~= "table" then dst[k] = {} end
            Merge(dst[k], v)
        elseif dst[k] == nil then
            dst[k] = v
        end
    end
end

function ns.ResetSettings(global)
    if global then
        local keep = { vendors = BuffShopDB.vendors, custom = BuffShopDB.custom,
                       rule = BuffShopDB.elixirRule, learned = BuffShopDB.elixirRuleLearned }
        wipe(BuffShopDB)
        BuffShopDB.vendors, BuffShopDB.custom = keep.vendors, keep.custom
        if keep.learned then BuffShopDB.elixirRule, BuffShopDB.elixirRuleLearned = keep.rule, true end
        Merge(BuffShopDB, DEFAULTS)
        BuffShopDB.schemaVersion = SCHEMA
    else
        wipe(BuffShopCharDB)
        Merge(BuffShopCharDB, CHAR_DEFAULTS)
        BuffShopCharDB.schemaVersion = SCHEMA
    end
end

-- [n] upgrades a saved table to version n. Versions 1-3 were "reset
-- everything", which is what a table older than 3 still gets.
local STEPS = {
    [3] = function(db, global) ns.ResetSettings(global) end,
    [4] = function(db) db.configVersion = nil end,   -- now schemaVersion
}

local function Upgrade(db, global)
    local from = tonumber(db.schemaVersion or db.configVersion) or 0
    for v = from + 1, SCHEMA do
        local step = STEPS[v]
        if step then
            local ok, err = pcall(step, db, global)
            if not ok then
                ns.Print("couldn't upgrade your settings (" .. tostring(err) .. "); using the defaults.")
                ns.ResetSettings(global)
                return
            end
        end
    end
    db.schemaVersion = SCHEMA
end

local function InitSettings()
    if type(BuffShopDB) ~= "table" then BuffShopDB = {} end
    if type(BuffShopCharDB) ~= "table" then BuffShopCharDB = {} end
    Upgrade(BuffShopDB, true)
    Upgrade(BuffShopCharDB, false)
    Merge(BuffShopDB, DEFAULTS)
    Merge(BuffShopCharDB, CHAR_DEFAULTS)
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
        InitSettings()
        ns.LoadCustom()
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
        if ns.byId[arg1] or ns.watchIds[arg1] then ns.QueueRefresh() end
    elseif event == "BAG_UPDATE_DELAYED" then
        ns.QueueRefresh()
    elseif event == "MERCHANT_SHOW" then
        ns.ScanMerchant()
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

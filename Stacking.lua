local ADDON, ns = ...

-- Which buffs exclude each other (WoW Forever rules, per Rankedboost's
-- stacking table): one flask; elixirs stack except two for the same stat;
-- one Well Fed food; one oil or stone per weapon; Winterfall and Distilled
-- Firewater are the same buff; one enchant per slot.
-- Rows are compared with each other and with the buffs on you right now
-- (read out of combat only: aura values can be secret in a fight).

ns.spellToItem = ns.spellToItem or {}

local GetItemSpell = (C_Item and C_Item.GetItemSpell) or GetItemSpell
local GetSpellName = (C_Spell and C_Spell.GetSpellName) or function(id)
    return GetSpellInfo and (GetSpellInfo(id))
end

local function Secret(v) return issecretvalue and issecretvalue(v) end

-- True when the game hides aura values from addons right now (in a fight, an
-- encounter or a restricted instance). Reading them then raises a taint error,
-- so the buff scan stops early instead.
local function AurasHidden()
    if InCombatLockdown and InCombatLockdown() then return true end
    local S = C_Secrets
    if S and S.ShouldAurasBeSecret then
        local ok, hidden = pcall(S.ShouldAurasBeSecret)
        if ok and hidden and not Secret(hidden) then return true end
    end
    return false
end

-- The groups an item takes a slot in; two items sharing a group don't stack.
function ns.StackGroups(it)
    local name = it.n or ""
    if it.c == "flask" then return { "flask" } end
    if it.c == "food" then return { "wellfed" } end
    if it.c == "weapon" then return { "weapon" } end
    if it.c == "potion" then return { "potion" } end
    if name:find("Firewater") then return { "firewater" } end
    if it.c == "enchant" then
        local slot = name:match("^Enchant (.-) %-")
        return slot and { "enchant:" .. slot } or {}
    end
    if it.c == "elixir" and BuffShopDB and BuffShopDB.elixirRule == "one" then return { "elixir" } end
    if it.c == "elixir" or it.c == "special" or it.c == "scroll" then
        local groups = {}
        local prefix = it.c == "scroll" and "scroll:" or "stat:"
        for _, tag in ipairs(ns.Tags(it) or {}) do
            if tag ~= "xp" then groups[#groups + 1] = prefix .. tag end
        end
        return groups
    end
    return {}
end

local RULE = {
    flask = "Only one flask at a time.",
    wellfed = "Only one Well Fed food at a time: a new one replaces the old.",
    weapon = "One oil or stone per weapon.",
    potion = "All potions share one 2-minute cooldown.",
    firewater = "Winterfall and Distilled Firewater are the same buff.",
    elixir = "Only one elixir at a time (learned from your buffs, or set with /bshop elixirs).",
}

-- ---------------------------------------------------------------------------
-- Your buffs right now
-- ---------------------------------------------------------------------------
local wellFedName
local function WellFedName()
    if not wellFedName then wellFedName = GetSpellName(19705) or "Well Fed" end
    return wellFedName
end

-- -> { [group] = { name = buff name, itemID = id or nil } }, { [itemID] = true }
function ns.ActiveBuffs()
    local groups, items, elixirs = {}, {}, {}
    if AurasHidden() then return groups, items, true end
    local wf = WellFedName()
    for i = 1, 60 do
        local name, spellID, expires
        if C_UnitAuras and C_UnitAuras.GetAuraDataByIndex then
            -- The game can still refuse (aura values secret for an addon): stop
            -- and report the buffs as unreadable, as in combat.
            local ok, a = pcall(C_UnitAuras.GetAuraDataByIndex, "player", i, "HELPFUL")
            if not ok then return {}, {}, true end
            if not a then break end
            name, spellID, expires = a.name, a.spellId, a.expirationTime
        elseif UnitBuff then
            local n, _, _, _, _, e, _, _, _, sid = UnitBuff("player", i)
            if not n then break end
            name, spellID, expires = n, sid, e
        else
            break
        end
        if not Secret(name) and not Secret(spellID) then
            if name == wf then groups.wellfed = { name = name } end
            local it = spellID and ns.spellToItem[spellID]
            if it then
                items[it.id] = true
                if it.c == "elixir" and not Secret(expires) then elixirs[it.id] = tonumber(expires) or 0 end
                for _, g in ipairs(ns.StackGroups(it)) do
                    groups[g] = { name = it.n or name, itemID = it.id }
                end
            end
        end
    end
    if GetWeaponEnchantInfo then
        local hasMain = GetWeaponEnchantInfo()
        if hasMain and not Secret(hasMain) then groups.weapon = groups.weapon or { name = "your weapon's current oil or stone" } end
    end
    ns.ObserveElixirs(elixirs)
    return groups, items, false
end

-- ---------------------------------------------------------------------------
-- Learning the elixir rule from your own buffs: an elixir with time left that
-- vanishes the moment another one appears means one elixir at a time; two
-- different elixirs up together means they stack.
-- ---------------------------------------------------------------------------
local lastElixirs
function ns.ObserveElixirs(now)
    local prev = lastElixirs
    lastElixirs = now
    if not prev or not BuffShopDB or BuffShopDB.elixirRuleSet then return end
    local count = 0
    for _ in pairs(now) do count = count + 1 end
    if count >= 2 and BuffShopDB.elixirRule ~= "stat" then
        BuffShopDB.elixirRule, BuffShopDB.elixirRuleLearned = "stat", true
        ns.Print("noticed two elixirs up at once: elixirs for different stats stack.")
        ns.QueueRefresh()
        return
    end
    local t = GetTime()
    local added = false
    for id in pairs(now) do if not prev[id] then added = true end end
    if not added then return end
    for id, exp in pairs(prev) do
        if not now[id] and exp > 0 and exp - t > 30 and BuffShopDB.elixirRule ~= "one" then
            BuffShopDB.elixirRule, BuffShopDB.elixirRuleLearned = "one", true
            ns.Print("a new elixir replaced the one you had: treating elixirs as one at a time (/bshop elixirs stat to undo).")
            ns.QueueRefresh()
            return
        end
    end
end

-- Know which spell each elixir casts, so buffs are recognised with the window closed.
local function MapElixirs()
    for _, it in ipairs(ns.items) do
        if it.c == "elixir" or it.c == "flask" then
            local _, spellID = GetItemSpell(it.id)
            if spellID then ns.spellToItem[spellID] = it end
        end
    end
end

local watcher = CreateFrame("Frame")
watcher:RegisterEvent("PLAYER_LOGIN")
pcall(watcher.RegisterUnitEvent, watcher, "UNIT_AURA", "player")
watcher:SetScript("OnEvent", function(_, event)
    if event == "PLAYER_LOGIN" then
        C_Timer.After(5, MapElixirs)
        C_Timer.After(30, MapElixirs)
    else
        ns.ActiveBuffs()
    end
end)

-- ---------------------------------------------------------------------------
-- Notes on the rows: r.active, r.replaces (a buff you have), r.overlaps
-- (other shown rows it doesn't stack with), r.rules (tooltip lines).
-- ---------------------------------------------------------------------------
function ns.AnnotateStacking(sections)
    -- Remember which spell each item casts, to recognise your buffs.
    for _, sec in ipairs(sections) do
        for _, r in ipairs(sec.rows) do
            if r.it.kind ~= "spell" then
                local _, spellID = GetItemSpell(r.it.id)
                if spellID then ns.spellToItem[spellID] = r.it end
            end
        end
    end
    local active, activeItems, inCombat = ns.ActiveBuffs()

    -- Shown, usable rows by group, to find overlaps between them.
    local byGroup = {}
    for _, sec in ipairs(sections) do
        for _, r in ipairs(sec.rows) do
            r.groups = ns.StackGroups(r.it)
            r.active, r.replaces, r.overlaps, r.rules = nil, nil, nil, nil
            if not r.upcoming then
                for _, g in ipairs(r.groups) do
                    byGroup[g] = byGroup[g] or {}
                    table.insert(byGroup[g], r)
                end
            end
        end
    end

    for _, sec in ipairs(sections) do
        for _, r in ipairs(sec.rows) do
            local rules, seenRule, overlaps, seenName = {}, {}, {}, {}
            for _, g in ipairs(r.groups) do
                local rule = RULE[g]
                if rule and not seenRule[rule] then seenRule[rule] = true; rules[#rules + 1] = rule end
                if not r.upcoming and (g:find("^stat:") or g:find("^scroll:") or g:find("^enchant:")) then
                    for _, other in ipairs(byGroup[g] or {}) do
                        if other ~= r and not seenName[other.st.name] then
                            seenName[other.st.name] = true
                            overlaps[#overlaps + 1] = other.st.name
                        end
                    end
                end
                local a = active[g]
                if a then
                    if a.itemID == r.it.id then
                        r.active = true
                    elseif not r.replaces and g ~= "potion" then
                        r.replaces = a.name
                    end
                end
            end
            if activeItems[r.it.id] then r.active = true end
            if r.active then r.replaces = nil end
            if #overlaps > 0 then r.overlaps = overlaps end
            if #rules > 0 then r.rules = rules end
        end
    end
    return inCombat
end

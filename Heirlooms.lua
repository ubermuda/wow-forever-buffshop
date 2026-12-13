local ADDON, ns = ...

-- "DIY heirlooms": a white or grey item with no level requirement, given an
-- endgame enchant, carries the enchant from level 1. The sets follow
-- Wowhead's WoW Forever guide "DIY Heirlooms: Enchanting Low-Level Gear for
-- Faster Leveling". The base items mustn't be soulbound, so you can buy them
-- and mail them to alts.
--
-- Each slot lists, per set, its enchants best first; the next ones are cheaper
-- picks, and stand in when the best one isn't in the game (yet).

local SHIELD = { WARRIOR = true, PALADIN = true, SHAMAN = true }

-- Base items (item IDs on Wowhead's WoW Forever database).
local SKINNING_KNIFE, CLUB, LARGE_CLUB, SHORT_STAFF = 7005, 2130, 2480, 2132
local ROSES, SHIELD_BASE = 3423, 1200

-- The role a view shops for, as a set of the guide.
local SET_BY_ROLE = { caster = "caster", healer = "healer", str = "str", agi = "agi", ranged = "hunter", tank = "tank" }

local NECK_NOTE = "Tarnished Silver Necklaces stack: one that stacks with a plain one loses its enchant. Keep it apart, and out of auto-sell addons."

-- Paladins can't use daggers, rogues dual wield one-handers, tanks with a
-- shield use a one-hander, everyone else a two-hander.
local function CasterWeapon(class) return class == "PALADIN" and CLUB or SKINNING_KNIFE end
local function MeleeWeapon(class, set)
    if set == "hunter" then return SHORT_STAFF end
    if class == "ROGUE" or (set == "tank" and SHIELD[class]) then return CLUB end
    return LARGE_CLUB
end
local function TwoHanded(class, set) return MeleeWeapon(class, set) ~= CLUB end

local MELEE_2H = { "Enchant Weapon - Crusader", "Enchant 2H Weapon - Strength", "Enchant Weapon - Fiery Weapon" }
local AGI_2H   = { "Enchant Weapon - Crusader", "Enchant 2H Weapon - Agility", "Enchant Weapon - Fiery Weapon" }
local MELEE_1H = { "Enchant Weapon - Crusader", "Enchant Weapon - Fiery Weapon" }

ns.HEIRLOOM_SLOTS = {
    { slot = "Main hand", base = CasterWeapon, ench = {
        caster = { "Enchant Weapon - Mighty Intellect", "Enchant Weapon - Spell Power" },
        healer = { "Enchant Weapon - Mighty Intellect", "Enchant Weapon - Healing Power" },
    } },
    { slot = "Weapon", base = MeleeWeapon, ench = function(class, set)
        if set == "hunter" then return { "Enchant 2H Weapon - Agility", "Enchant Weapon - Crusader" } end
        if not TwoHanded(class, set) then return MELEE_1H end
        if set == "agi" then return AGI_2H end
        if set == "str" or set == "tank" then return MELEE_2H end
    end },
    { slot = "Off-hand", base = ROSES, ench = {
        caster = { "Enchant Off-Hand - Wisdom" }, healer = { "Enchant Off-Hand - Wisdom" },
    } },
    { slot = "Shield", base = SHIELD_BASE, classes = SHIELD, ench = {
        tank = { "Enchant Shield - Excellent Stamina", "Enchant Shield - Greater Stamina" },
    } },
    { slot = "Chest", base = 2121, ench = {
        caster = { "Enchant Chest - Major Intellect" }, healer = { "Enchant Chest - Major Intellect" },
        str = { "Enchant Chest - Greater Stats" }, agi = { "Enchant Chest - Greater Stats" },
        hunter = { "Enchant Chest - Greater Stats" }, tank = { "Enchant Chest - Greater Stats" },
    } },
    { slot = "Bracers", base = 3600, ench = {
        caster = { "Enchant Bracer - Greater Spellpower", "Enchant Bracer - Greater Intellect" },
        healer = { "Enchant Bracer - Greater Spellpower", "Enchant Bracer - Mana Regeneration" },
        str = { "Enchant Bracer - Superior Strength" },
        agi = { "Enchant Bracer - Superior Agility" }, hunter = { "Enchant Bracer - Superior Agility" },
        tank = { "Enchant Bracer - Superior Strength", "Enchant Bracer - Superior Stamina" },
    } },
    { slot = "Gloves", base = 2119, ench = {
        caster = { "Enchant Gloves - Healing Power" }, healer = { "Enchant Gloves - Healing Power" },
        str = { "Enchant Gloves - Superior Strength", "Enchant Gloves - Greater Strength" },
        tank = { "Enchant Gloves - Superior Strength", "Enchant Gloves - Greater Strength" },
        agi = { "Enchant Gloves - Superior Agility", "Enchant Gloves - Greater Agility" },
        hunter = { "Enchant Gloves - Superior Agility", "Enchant Gloves - Greater Agility" },
    } },
    { slot = "Boots", base = 2117, ench = function() return { "Enchant Boots - Speed", "Enchant Boots - Minor Speed" } end },
    { slot = "Cloak", base = 2570, ench = {
        caster = { "Enchant Cloak - Greater Resistance" }, healer = { "Enchant Cloak - Greater Resistance" },
        str = { "Enchant Cloak - Agility", "Enchant Cloak - Lesser Agility" },
        agi = { "Enchant Cloak - Agility", "Enchant Cloak - Lesser Agility" },
        hunter = { "Enchant Cloak - Agility", "Enchant Cloak - Lesser Agility" },
        tank = { "Enchant Cloak - Agility", "Enchant Cloak - Superior Defense" },
    } },
    { slot = "Neck", base = 9333, note = NECK_NOTE, ench = {
        caster = { "Enchant Necklace - Spell Power" }, healer = { "Enchant Necklace - Spell Power" },
        str = { "Enchant Necklace - Strength" }, tank = { "Enchant Necklace - Strength" },
        agi = { "Enchant Necklace - Agility" }, hunter = { "Enchant Necklace - Agility" },
    } },
}

-- Every base item, for name loading and for where-to-get-it data.
function ns.HeirloomBases()
    local ids = { SKINNING_KNIFE, CLUB, LARGE_CLUB, SHORT_STAFF }
    for _, s in ipairs(ns.HEIRLOOM_SLOTS) do
        if type(s.base) == "number" then ids[#ids + 1] = s.base end
    end
    return ids
end
-- A base item as a list item (for where-to-get-it and counts), one table per ID.
local bases = {}
function ns.BaseItem(id)
    bases[id] = bases[id] or { id = id, c = "gear" }
    return bases[id]
end

ns.watchIds = ns.watchIds or {}
for _, id in ipairs(ns.HeirloomBases()) do ns.watchIds[id] = true end

-- The enchant as a list item: WoW Forever's enchant scroll when ForeverDB
-- lists one, else the Classic enchant spell. One table per slot and enchant,
-- kept, so the caches keyed by item stay warm.
local scrollByName, scrollCount = {}, -1
local function Scrolls()
    if scrollCount ~= #ns.items then
        scrollByName, scrollCount = {}, #ns.items
        for _, it in ipairs(ns.items) do
            if it.c == "enchant" and it.kind ~= "spell" and it.n then scrollByName[it.n] = it end
        end
    end
    return scrollByName
end

local made = {}
local function HeirloomItem(slot, base, name)
    local key = slot.slot .. ":" .. base .. ":" .. name
    local scroll = Scrolls()[name]
    local it = made[key]
    if it and ((scroll and it.id == scroll.id and it.kind == nil) or (not scroll and it.kind == "spell")) then return it end
    if scroll then
        it = { id = scroll.id, n = name, l = 1 }
    else
        local info = ns.EnchantInfo and ns.EnchantInfo(name)
        if not (info and info.spell) then return nil end
        it = { id = info.spell, kind = "spell", n = name, l = 1 }
    end
    it.c, it.src, it.enchant, it.base, it.slot, it.note = "heirloom", "enchanter", name, base, slot.slot, slot.note
    made[key] = it
    return it
end

-- The rows of the DIY heirlooms section for a view. Best only keeps the best
-- enchant per slot (the others are in its tooltip); off, every pick shows.
function ns.HeirloomRows(view, info)
    local set = SET_BY_ROLE[view.role] or "str"
    local class = view.class
    local rows = {}
    for _, slot in ipairs(ns.HEIRLOOM_SLOTS) do
        local list = slot.ench
        if type(list) == "function" then list = list(class, set) else list = list[set] end
        if list and (not slot.classes or slot.classes[class]) then
            local base = slot.base
            if type(base) == "function" then base = base(class, set) end
            local picks = {}
            for _, name in ipairs(list) do
                local it = HeirloomItem(slot, base, name)
                local st = it and ns.ItemState(it)
                if st == "pending" then
                    info.pending = info.pending + 1
                elseif type(st) == "table" and not st.bad then
                    picks[#picks + 1] = { it = it, st = st, score = 1 }
                end
            end
            if #picks > 0 then
                if BuffShopDB.bestOnly then
                    local keep = picks[1]
                    keep.cheaper = {}
                    for i = 2, #picks do keep.cheaper[#keep.cheaper + 1] = picks[i].st.name end
                    rows[#rows + 1] = keep
                else
                    for _, p in ipairs(picks) do rows[#rows + 1] = p end
                end
            end
        end
    end
    return rows
end

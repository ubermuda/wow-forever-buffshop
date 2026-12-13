-- BuffShop data: roles, classes and the consumables catalogue.
-- Item IDs are Classic IDs. Required level and effect text are read from the
-- WoW Forever client at runtime, so `l` below is only a fallback.
-- Items whose client name doesn't match `n` (English clients) are hidden; run
-- /bshop audit to list them.
local _, ns = ...

ns.CLASSES = { "WARRIOR", "PALADIN", "HUNTER", "ROGUE", "PRIEST", "SHAMAN", "MAGE", "WARLOCK", "DRUID" }

ns.CLASS_DEFAULT_ROLE = {
    WARRIOR = "str", PALADIN = "str", HUNTER = "ranged", ROGUE = "agi",
    PRIEST = "healer", SHAMAN = "caster", MAGE = "caster", WARLOCK = "caster", DRUID = "caster",
}

-- w = how much the role cares about each stat tag (0 or missing = hidden).
-- Checked against the WoW Forever stat guides (Icy Veins, Method, Warcraft
-- Tavern, Dec 2026). Hit and Haste come from Forever items read from ForeverDB.
ns.ROLES = {
    -- Prot Warrior: Stamina > Expertise > Hit > Defense > Armor > Crit > Agility > Strength
    tank   = { label = "Tank",             w = { hit = 2, xp = 1, sta = 3, hp = 3, kit = 3, armor = 2.5, hpregen = 2, spike = 2, agi = 1.5, str = 1, ap = 1, crit = 1, speed = 1, spi = 0.5 } },
    -- Fury/Arms: Hit > Strength/Crit > Haste > Attack Power > Agility
    str    = { label = "Melee (Strength)", w = { hit = 3, haste = 2, xp = 1, str = 3, crit = 3, stone = 3, ap = 2, agi = 1.5, sta = 1, hp = 1, kit = 1, speed = 1, spi = 0.5 } },
    -- Rogue/Feral: Hit > Agility > Attack Power > Crit > Strength
    agi    = { label = "Melee (Agility)",  w = { hit = 3, haste = 2, xp = 1, agi = 3, ap = 2.5, crit = 2.5, stone = 3, str = 1.5, sta = 1, hp = 1, kit = 1, speed = 1, spi = 0.5 } },
    -- Hunter: Crit > Agility > Attack Power; Intellect = Agility with Careful Aim (MM)
    ranged = { label = "Ranged (Hunter)",  w = { hit = 3, haste = 2, xp = 1, agi = 3, scope = 3, crit = 2.5, ap = 2, int = 2, sta = 1, hp = 1, kit = 1, speed = 1, mp5 = 1, spi = 0.5 } },
    -- Mage/Warlock/Elemental/Balance: Hit > Spell Power > Crit > Intellect > Mp5 > Spirit
    caster = { label = "Caster DPS",       w = { hit = 3, haste = 2, xp = 1, sp = 3, int = 2, mp5 = 1.5, spi = 1, sta = 1, hp = 1, kit = 1, speed = 1 } },
    -- Healers: Healing Power first, then mana (class order below)
    healer = { label = "Healer",           w = { haste = 1.5, xp = 1, heal = 3, mp5 = 2.5, int = 2, spi = 1.5, sta = 1, hp = 1, kit = 1, speed = 1 } },
}

-- Per-class changes on top of a role's weights (nil removes a stat).
ns.CLASS_WEIGHTS = {
    PALADIN = {
        -- Holy: Healing > Intellect > Crit/Spirit > Mp5
        healer = { int = 2.5, spi = 1.5, mp5 = 1.5 },
        -- Ret: Hit > Strength > Crit > Attack Power > Haste > Agility, plus some Spell Power
        str    = { ap = 2, agi = 1.5, sp = 1, holy = 1 },
        -- Prot: Stamina > Defense > Spell Power > Intellect > Strength
        tank   = { sp = 2, int = 1.5, agi = 1, holy = 1.5 },
    },
    PRIEST = {
        -- Holy: Healing >= Spirit > Mp5 > Intellect
        healer = { spi = 2.5, mp5 = 2.5, int = 2 },
        caster = { shadow = 3 },
    },
    -- School elixirs: untick the schools your spec doesn't use in Stats.
    MAGE    = { caster = { fire = 3, frost = 3, arcane = 3 } },
    WARLOCK = { caster = { shadow = 3, fire = 3 } },
    SHAMAN = {
        -- Enhancement: Hit > Strength > Intellect > Crit/Agility > Spirit/Mp5.
        -- Agility gives a Shaman no Attack Power; raw AP is worth half a Strength.
        str    = { int = 2, agi = 1, ap = 1.5, sp = 1, mp5 = 0.5 },
        caster = { nature = 3 },
    },
    DRUID = {
        -- Bear: Agility ahead of Strength
        tank   = { agi = 2.5, str = 1.5, spike = 0 },   -- no shields
        caster = { nature = 3, arcane = 3 },
    },
}

local merged = {}
-- The weights for a role as played by a class: { w = { stat = weight } }.
function ns.Weights(roleKey, class)
    local key = roleKey .. ":" .. (class or "")
    if merged[key] then return merged[key] end
    local base = (ns.ROLES[roleKey] or ns.ROLES.str).w
    local w = {}
    for k, v in pairs(base) do w[k] = v end
    local extra = class and ns.CLASS_WEIGHTS[class] and ns.CLASS_WEIGHTS[class][roleKey]
    if extra then for k, v in pairs(extra) do w[k] = v end end
    for k, v in pairs(w) do if v == 0 then w[k] = nil end end
    merged[key] = { w = w }
    return merged[key]
end

-- Talent specs, in the game's tree order. Used to read your spec from your
-- talent points (English names first, else the tree's position).
ns.SPEC_NAMES = {
    WARRIOR = { "Arms", "Fury", "Protection" },
    PALADIN = { "Holy", "Protection", "Retribution" },
    HUNTER  = { "Beast Mastery", "Marksmanship", "Survival" },
    ROGUE   = { "Assassination", "Combat", "Subtlety" },
    PRIEST  = { "Discipline", "Holy", "Shadow" },
    SHAMAN  = { "Elemental", "Enhancement", "Restoration" },
    MAGE    = { "Arcane", "Fire", "Frost" },
    WARLOCK = { "Affliction", "Demonology", "Destruction" },
    DRUID   = { "Balance", "Feral", "Restoration" },
}

-- What the Spec dropdown offers, and the role each one shops for. `tree` is
-- the talent tree it belongs to (Feral has two entries for one tree).
ns.SPECS = {
    WARRIOR = { { name = "Arms", role = "str" }, { name = "Fury", role = "str" }, { name = "Protection", role = "tank" } },
    PALADIN = { { name = "Holy", role = "healer" }, { name = "Protection", role = "tank" }, { name = "Retribution", role = "str" } },
    HUNTER  = { { name = "Beast Mastery", role = "ranged" }, { name = "Marksmanship", role = "ranged" }, { name = "Survival", role = "agi" } },
    ROGUE   = { { name = "Assassination", role = "agi" }, { name = "Combat", role = "agi" }, { name = "Subtlety", role = "agi" } },
    PRIEST  = { { name = "Discipline", role = "healer" }, { name = "Holy", role = "healer" }, { name = "Shadow", role = "caster" } },
    SHAMAN  = { { name = "Elemental", role = "caster" }, { name = "Enhancement", role = "str" }, { name = "Restoration", role = "healer" } },
    MAGE    = { { name = "Arcane", role = "caster" }, { name = "Fire", role = "caster" }, { name = "Frost", role = "caster" } },
    WARLOCK = { { name = "Affliction", role = "caster" }, { name = "Demonology", role = "caster" }, { name = "Destruction", role = "caster" } },
    DRUID   = { { name = "Balance", role = "caster" }, { name = "Feral (Cat)", role = "agi", tree = 2 },
                { name = "Restoration", role = "healer" }, { name = "Feral (Bear)", role = "tank", tree = 2 } },
}

-- The spec shown for a class when it isn't your own (or you have no talents yet).
ns.DEFAULT_SPEC = {
    WARRIOR = 2, PALADIN = 3, HUNTER = 1, ROGUE = 2, PRIEST = 2,
    SHAMAN = 1, MAGE = 3, WARLOCK = 1, DRUID = 1,
}

-- Per-spec changes to the role's defaults: true switches a stat off, false
-- switches it back on. Schools a spec doesn't cast are off.
ns.SPEC_OFF = {
    MAGE    = { { fire = true, frost = true }, { frost = true, arcane = true }, { fire = true, arcane = true } },
    WARLOCK = { { fire = true }, { fire = true }, {} },
    -- Holy: Healing > Intellect > Crit > Mp5 > Spirit
    PALADIN = { { spi = true }, {}, {} },
    -- Elemental: mana hungry, Spirit weak; Enhancement: no mana stats; Resto: Spirit weak
    SHAMAN  = { { mp5 = false, spi = true }, { mp5 = true }, { spi = true } },
    -- Balance: Hit > Crit > Spell Power > Intellect
    DRUID   = { { spi = true }, {}, {}, {} },
}

-- Stats a role starts with switched off (Stats dropdown turns them back on).
-- Stamina/health/armor kits/speed are noise for damage and healers; a tank
-- doesn't shop for Spirit. XP only ever counts on food that gives nothing else.
ns.DEFAULT_OFF = {
    caster = { sta = true, hp = true, kit = true, speed = true },   -- Mp5 ranks above Spirit for casters
    healer = { sta = true, hp = true, kit = true, speed = true },
    str    = { sta = true, hp = true, kit = true, speed = true, spi = true },
    agi    = { sta = true, hp = true, kit = true, speed = true, spi = true },
    ranged = { sta = true, hp = true, kit = true, speed = true, spi = true, mp5 = true },
    tank   = { spi = true, speed = true },
}

-- Profiles: each keeps its own Stats and Show choices, per character. A new
-- profile starts from its base. true = off/hidden, false = on.
ns.PROFILE_BASES = {
    -- Questing alone: staying alive and getting around matter; flasks and
    -- world buffs are wasted.
    solo    = { label = "Solo", stats = { sta = false, speed = false }, hide = { flask = true, special = true } },
    -- Dungeons and raids: the spec's damage/healing/tank stats, everything shown.
    dungeon = { label = "Dungeon", stats = {}, hide = {} },
}

-- Short names for the stat chips.
ns.CHIP_LABELS = {
    hit = "Hit", haste = "Haste", xp = "XP", nature = "Nature dmg", arcane = "Arcane dmg", holy = "Holy dmg",
    sp = "Spell dmg", fire = "Fire dmg", frost = "Frost dmg", shadow = "Shadow dmg", heal = "Healing", int = "Int", spi = "Spi", mp5 = "Mana regen",
    sta = "Sta", hp = "Max HP", str = "Str", agi = "Agi", ap = "AP", crit = "Crit",
    armor = "Armor", hpregen = "HP regen", stone = "Weapon dmg", kit = "Armor kits",
    speed = "Speed", spike = "Shield spikes", scope = "Scopes",
}

ns.CATEGORIES = {
    { key = "flask",   title = "Flasks" },
    { key = "elixir",  title = "Elixirs" },
    { key = "potion",  title = "Buff potions" },
    { key = "food",    title = "Food (Well Fed)" },
    { key = "drink",   title = "Drinks (stack with food)" },
    { key = "scroll",  title = "Scrolls" },
    { key = "weapon",  title = "Weapon oils & stones" },
    { key = "gear",    title = "Permanent upgrades" },
    { key = "enchant", title = "Enchants" },
    { key = "heirloom", title = "DIY heirlooms (enchanted low-level gear)" },
    { key = "special", title = "Special buffs" },
    { key = "custom",  title = "My items" },
}

ns.SOURCES = {
    alch  = "Alchemy / AH",
    cook  = "Cooking / AH",
    drop  = "World drop / AH",
    bs    = "Blacksmithing / AH",
    ench  = "Enchanting / AH",
    quest = "Quest reward",
    rep   = "Reputation vendor",
    vend  = "Vendor",
    lw    = "Leatherworking / AH",
    eng   = "Engineering / AH",
    enchanter = "Enchanter or AH",
    ah = "AH / crafted",
    custom = "Added by you",
}

ns.STAT_LABELS = {
    str = "Strength", agi = "Agility", sta = "Stamina", int = "Intellect", spi = "Spirit",
    ap = "Attack Power", sp = "Spell damage", fire = "Fire damage", frost = "Frost damage", shadow = "Shadow damage", heal = "Healing", mp5 = "Mana regen",
    hpregen = "Health regen", hp = "Max health", armor = "Armor", crit = "Crit", stone = "Weapon damage",
    hit = "Hit", haste = "Haste", xp = "XP bonus", nature = "Nature damage", arcane = "Arcane damage", holy = "Holy damage",
    kit = "Armor", spike = "Shield damage", scope = "Ranged damage", speed = "Speed",
}

local FIRE   = { MAGE = true, WARLOCK = true }
local FROST  = { MAGE = true }
local SHADOW = { WARLOCK = true, PRIEST = true }
local HOLY   = { PALADIN = true, PRIEST = true }

-- id, n = English name, c = category, l = fallback level, s = stat tags,
-- line = items on the same line replace each other (best one wins),
-- src = source key, where = extra source hint, classes = class filter,
-- avail = the level you can realistically get it at (a Dire Maul drink has no
-- level requirement, but you won't be in Dire Maul at 27).
ns.items = {
    -- Flasks
    { id = 13510, n = "Flask of the Titans",          c = "flask", l = 50, s = { "hp" },  line = "hp",  src = "alch", where = "Needs a flask lab to craft" },
    { id = 13511, n = "Flask of Distilled Wisdom",    c = "flask", l = 50, s = { "int", "mp5" }, line = "int+mp5", src = "alch" },
    { id = 13512, n = "Flask of Supreme Power",       c = "flask", l = 50, s = { "sp" },  line = "sp",   src = "alch" },

    -- Elixirs
    { id = 2454,  n = "Elixir of Minor Strength",    c = "elixir", l = 1,  s = { "str" },   line = "str",   src = "alch" },
    { id = 3391,  n = "Elixir of Ogre Strength",    c = "elixir", l = 20, s = { "str" },   line = "str",   src = "alch" },
    { id = 6662,  n = "Elixir of Giant Growth",       c = "elixir", l = 18, s = { "str" },   line = "str",   src = "alch" },
    { id = 9206,  n = "Elixir of Greater Strength",             c = "elixir", l = 48, s = { "str" },   line = "str",   src = "alch" },
    { id = 13453, n = "Elixir of Brute Force",        c = "elixir", l = 46, s = { "str", "sta" }, line = "sta+str", src = "alch" },
    { id = 2457,  n = "Elixir of Minor Agility",      c = "elixir", l = 2,  s = { "agi" },   line = "agi",   src = "alch" },
    { id = 3390,  n = "Elixir of Lesser Agility",     c = "elixir", l = 8,  s = { "agi" },   line = "agi",   src = "alch" },
    { id = 8949,  n = "Elixir of Agility",            c = "elixir", l = 27, s = { "agi" },   line = "agi",   src = "alch" },
    { id = 9187,  n = "Elixir of Greater Agility",    c = "elixir", l = 38, s = { "agi" },   line = "agi",   src = "alch" },
    { id = 13452, n = "Elixir of the Mongoose",       c = "elixir", l = 46, s = { "agi", "crit" }, line = "agi", src = "alch" },
    { id = 2458,  n = "Elixir of Minor Fortitude",    c = "elixir", l = 2,  s = { "hp" },    line = "hp",    src = "alch" },
    { id = 3825,  n = "Elixir of Lesser Fortitude",          c = "elixir", l = 25, s = { "hp" },    line = "hp",    src = "alch" },
    { id = 5997,  n = "Elixir of Minor Defense",      c = "elixir", l = 1,  s = { "armor" }, line = "armor", src = "alch" },
    { id = 3389,  n = "Elixir of Lesser Defense",            c = "elixir", l = 16, s = { "armor" }, line = "armor", src = "alch" },
    { id = 8951,  n = "Elixir of Defense",    c = "elixir", l = 29, s = { "armor" }, line = "armor", src = "alch" },
    { id = 13445, n = "Elixir of Greater Defense",   c = "elixir", l = 43, s = { "armor" }, line = "armor", src = "alch" },
    { id = 3382,  n = "Minor Troll's Blood Elixir",    c = "elixir", l = 1,  s = { "hpregen" }, line = "hpregen", src = "alch" },
    { id = 3388,  n = "Lesser Troll's Blood Elixir",  c = "elixir", l = 15, s = { "hpregen" }, line = "hpregen", src = "alch" },
    { id = 3826,  n = "Troll's Blood Elixir",  c = "elixir", l = 26, s = { "hpregen" }, line = "hpregen", src = "alch" },
    { id = 20004, n = "Major Troll's Blood Elixir",   c = "elixir", l = 53, s = { "hpregen" }, line = "hpregen", src = "alch" },
    { id = 3383,  n = "Elixir of Wisdom",             c = "elixir", l = 10, s = { "int" },   line = "int",   src = "alch" },
    { id = 9179,  n = "Elixir of Greater Intellect",  c = "elixir", l = 37, s = { "int" },   line = "int",   src = "alch" },
    { id = 13447, n = "Elixir of the Sages",          c = "elixir", l = 38, s = { "int", "spi" }, line = "int+spi", src = "alch" },
    { id = 20007, n = "Mageblood Elixir",             c = "elixir", l = 40, s = { "mp5" },   line = "mp5",   src = "alch" },
    { id = 9155,  n = "Arcane Elixir",                c = "elixir", l = 37, s = { "sp" },    line = "sp",    src = "alch" },
    { id = 13454, n = "Greater Arcane Elixir",        c = "elixir", l = 47, s = { "sp" },    line = "sp",    src = "alch" },
    { id = 6373,  n = "Elixir of Fire Power",          c = "elixir", l = 18, s = { "fire" },    line = "fire",   src = "alch", classes = FIRE },
    { id = 21546, n = "Elixir of Holy Power",         c = "elixir", l = 40, s = { "holy" }, line = "holy", src = "alch", classes = HOLY },
    { id = 17708, n = "Elixir of Frost Power",        c = "elixir", l = 28, s = { "frost" },    line = "frost",  src = "alch", classes = FROST },
    { id = 9264,  n = "Elixir of Shadow Power",       c = "elixir", l = 40, s = { "shadow" },    line = "shadow", src = "alch", classes = SHADOW },

    -- Food: in Forever every cooked food is one stat + 5% kill XP (Well Fed, 15 min).
    { id = 6888, n = "Herb Baked Egg", c = "food", l = 1, s = { "sta", "xp" }, src = "cook" },
    { id = 5472, n = "Kaldorei Spider Kabob", c = "food", l = 5, s = { "sta", "xp" }, src = "cook" },
    { id = 2888, n = "Beer Basted Boar Ribs", c = "food", l = 5, s = { "str", "xp" }, src = "cook" },
    { id = 2680, n = "Spiced Wolf Meat", c = "food", l = 1, s = { "agi", "xp" }, src = "cook" },
    { id = 724, n = "Goretusk Liver Pie", c = "food", l = 5, s = { "str", "xp" }, src = "cook" },
    { id = 2683, n = "Crab Cake", c = "food", l = 5, s = { "int", "xp" }, src = "cook" },
    { id = 2684, n = "Coyote Steak", c = "food", l = 5, s = { "agi", "xp" }, src = "cook" },
    { id = 1082, n = "Redridge Goulash", c = "food", l = 10, s = { "int", "xp" }, src = "cook" },
    { id = 2687, n = "Dry Pork Ribs", c = "food", l = 10, s = { "str", "xp" }, src = "cook" },
    { id = 3662, n = "Crocolisk Steak", c = "food", l = 15, s = { "agi", "xp" }, src = "cook" },
    { id = 3726, n = "Big Bear Steak", c = "food", l = 15, s = { "str", "xp" }, src = "cook" },
    { id = 3727, n = "Hot Lion Chops", c = "food", l = 15, s = { "agi", "xp" }, src = "cook" },
    { id = 1017, n = "Seasoned Wolf Kabob", c = "food", l = 15, s = { "agi", "xp" }, src = "cook" },
    { id = 3664, n = "Crocolisk Gumbo", c = "food", l = 20, s = { "agi", "xp" }, src = "cook" },
    { id = 3729, n = "Soothing Turtle Bisque", c = "food", l = 25, s = { "sta", "xp" }, src = "cook" },
    { id = 12209, n = "Lean Wolf Steak", c = "food", l = 25, s = { "agi", "xp" }, src = "cook" },
    { id = 12210, n = "Roast Raptor", c = "food", l = 25, s = { "int", "xp" }, src = "cook" },
    { id = 12213, n = "Carrion Surprise", c = "food", l = 25, s = { "sta", "xp" }, src = "cook" },
    { id = 12214, n = "Mystery Stew", c = "food", l = 25, s = { "sta", "xp" }, src = "cook" },
    { id = 12215, n = "Heavy Kodo Stew", c = "food", l = 35, s = { "sta", "xp" }, src = "cook" },
    { id = 12216, n = "Spiced Chili Crab", c = "food", l = 35, s = { "int", "xp" }, src = "cook" },
    { id = 17222, n = "Spider Sausage", c = "food", l = 35, s = { "sta", "xp" }, src = "cook" },
    { id = 12218, n = "Monster Omelet", c = "food", l = 40, s = { "sta", "xp" }, src = "cook" },
    { id = 18045, n = "Tender Wolf Steak", c = "food", l = 40, s = { "agi", "xp" }, src = "cook" },
    { id = 21072, n = "Smoked Sagefish", c = "food", l = 10, s = { "sp", "xp" }, src = "cook" },
    { id = 21217, n = "Sagefish Delight", c = "food", l = 30, s = { "sp", "xp" }, src = "cook" },
    { id = 13931, n = "Nightfin Soup", c = "food", l = 35, s = { "sp", "xp" }, src = "cook" },
    { id = 13935, n = "Baked Salmon", c = "food", l = 45, s = { "sp", "xp" }, src = "cook" },
    { id = 13928, n = "Grilled Squid", c = "food", l = 35, s = { "crit", "xp" }, src = "cook" },
    { id = 13927, n = "Cooked Glossy Mightfish", c = "food", l = 35, s = { "ap", "xp" }, src = "cook" },
    { id = 18254, n = "Runn Tum Tuber Surprise", c = "food", l = 45, s = { "int", "xp" }, src = "cook" },
    { id = 20452, n = "Smoked Desert Dumplings", c = "food", l = 45, s = { "str", "xp" }, src = "cook" },
    { id = 21023, n = "Dirge's Kickin' Chimaerok Chops", c = "food", l = 55, s = { "sta" }, line = "sta", src = "cook" },
    { id = 13810, n = "Blessed Sunfruit",             c = "food", l = 45, s = { "str" }, line = "str", src = "rep", where = "Argent Dawn", avail = 50 },
    { id = 13813, n = "Blessed Sunfruit Juice",       c = "food", l = 45, s = { "spi" }, line = "spi", src = "rep", where = "Argent Dawn", avail = 50 },

    -- Drinks
    { id = 18269, n = "Gordok Green Grog",            c = "drink", l = 1, s = { "sta" }, line = "sta", src = "vend", where = "Dire Maul", avail = 55 },
    { id = 21151, n = "Rumsey Rum Black Label",       c = "drink", l = 1, s = { "sta" }, line = "sta", src = "drop", avail = 40 },
    { id = 18284, n = "Kreeg's Stout Beatdown",       c = "drink", l = 1, s = { "spi" }, line = "spi", src = "vend", where = "Dire Maul", avail = 55 },

    -- Scrolls (I..IV)
    { id = 3012,  n = "Scroll of Agility",            c = "scroll", l = 1,  s = { "agi" }, line = "agi", src = "drop" },
    { id = 1477,  n = "Scroll of Agility II",         c = "scroll", l = 15, s = { "agi" }, line = "agi", src = "drop" },
    { id = 4425,  n = "Scroll of Agility III",        c = "scroll", l = 30, s = { "agi" }, line = "agi", src = "drop" },
    { id = 10309, n = "Scroll of Agility IV",         c = "scroll", l = 45, s = { "agi" }, line = "agi", src = "drop" },
    { id = 954,   n = "Scroll of Strength",           c = "scroll", l = 1,  s = { "str" }, line = "str", src = "drop" },
    { id = 2289,  n = "Scroll of Strength II",        c = "scroll", l = 15, s = { "str" }, line = "str", src = "drop" },
    { id = 4426,  n = "Scroll of Strength III",       c = "scroll", l = 30, s = { "str" }, line = "str", src = "drop" },
    { id = 10310, n = "Scroll of Strength IV",        c = "scroll", l = 45, s = { "str" }, line = "str", src = "drop" },
    { id = 1180,  n = "Scroll of Stamina",            c = "scroll", l = 1,  s = { "sta" }, line = "sta", src = "drop" },
    { id = 1711,  n = "Scroll of Stamina II",         c = "scroll", l = 15, s = { "sta" }, line = "sta", src = "drop" },
    { id = 4422,  n = "Scroll of Stamina III",        c = "scroll", l = 30, s = { "sta" }, line = "sta", src = "drop" },
    { id = 10307, n = "Scroll of Stamina IV",         c = "scroll", l = 45, s = { "sta" }, line = "sta", src = "drop" },
    { id = 955,   n = "Scroll of Intellect",          c = "scroll", l = 1,  s = { "int" }, line = "int", src = "drop" },
    { id = 2290,  n = "Scroll of Intellect II",       c = "scroll", l = 15, s = { "int" }, line = "int", src = "drop" },
    { id = 4419,  n = "Scroll of Intellect III",      c = "scroll", l = 30, s = { "int" }, line = "int", src = "drop" },
    { id = 10308, n = "Scroll of Intellect IV",       c = "scroll", l = 45, s = { "int" }, line = "int", src = "drop" },
    { id = 1181,  n = "Scroll of Spirit",             c = "scroll", l = 1,  s = { "spi" }, line = "spi", src = "drop" },
    { id = 1712,  n = "Scroll of Spirit II",          c = "scroll", l = 15, s = { "spi" }, line = "spi", src = "drop" },
    { id = 4424,  n = "Scroll of Spirit III",         c = "scroll", l = 30, s = { "spi" }, line = "spi", src = "drop" },
    { id = 10306, n = "Scroll of Spirit IV",          c = "scroll", l = 45, s = { "spi" }, line = "spi", src = "drop" },
    { id = 3013,  n = "Scroll of Protection",         c = "scroll", l = 1,  s = { "armor" }, line = "armor", src = "drop" },
    { id = 1478,  n = "Scroll of Protection II",      c = "scroll", l = 15, s = { "armor" }, line = "armor", src = "drop" },
    { id = 4421,  n = "Scroll of Protection III",     c = "scroll", l = 30, s = { "armor" }, line = "armor", src = "drop" },
    { id = 10305, n = "Scroll of Protection IV",      c = "scroll", l = 45, s = { "armor" }, line = "armor", src = "drop" },

    -- Weapon enhancements
    { id = 2862,  n = "Rough Sharpening Stone",       c = "weapon", l = 1,  s = { "stone" }, line = "sharpen", src = "bs", where = "Bladed weapons" },
    { id = 2863,  n = "Coarse Sharpening Stone",      c = "weapon", l = 15, s = { "stone" }, line = "sharpen", src = "bs", where = "Bladed weapons" },
    { id = 2871,  n = "Heavy Sharpening Stone",       c = "weapon", l = 25, s = { "stone" }, line = "sharpen", src = "bs", where = "Bladed weapons" },
    { id = 7964,  n = "Solid Sharpening Stone",       c = "weapon", l = 35, s = { "stone" }, line = "sharpen", src = "bs", where = "Bladed weapons" },
    { id = 12404, n = "Dense Sharpening Stone",       c = "weapon", l = 45, s = { "stone" }, line = "sharpen", src = "bs", where = "Bladed weapons" },
    { id = 18262, n = "Elemental Sharpening Stone",   c = "weapon", l = 50, s = { "crit", "stone" }, line = "elemental", src = "bs" },
    { id = 3239,  n = "Rough Weightstone",            c = "weapon", l = 1,  s = { "stone" }, line = "weight", src = "bs", where = "Blunt weapons" },
    { id = 3240,  n = "Coarse Weightstone",           c = "weapon", l = 15, s = { "stone" }, line = "weight", src = "bs", where = "Blunt weapons" },
    { id = 3241,  n = "Heavy Weightstone",            c = "weapon", l = 25, s = { "stone" }, line = "weight", src = "bs", where = "Blunt weapons" },
    { id = 7965,  n = "Solid Weightstone",            c = "weapon", l = 35, s = { "stone" }, line = "weight", src = "bs", where = "Blunt weapons" },
    { id = 12643, n = "Dense Weightstone",            c = "weapon", l = 45, s = { "stone" }, line = "weight", src = "bs", where = "Blunt weapons" },
    { id = 20744, n = "Minor Wizard Oil",             c = "weapon", l = 5,  s = { "sp" }, line = "wizard", src = "ench" },
    { id = 20746, n = "Lesser Wizard Oil",            c = "weapon", l = 30, s = { "sp" }, line = "wizard", src = "ench" },
    { id = 20750, n = "Wizard Oil",                   c = "weapon", l = 40, s = { "sp", "heal" }, line = "wizard", src = "ench" },
    { id = 20749, n = "Brilliant Wizard Oil",         c = "weapon", l = 45, s = { "sp", "heal" }, line = "wizard", src = "ench" },
    { id = 20745, n = "Minor Mana Oil",               c = "weapon", l = 20, s = { "mp5" }, line = "mana", src = "ench" },
    { id = 20747, n = "Lesser Mana Oil",              c = "weapon", l = 40, s = { "mp5" }, line = "mana", src = "ench" },
    { id = 20748, n = "Brilliant Mana Oil",           c = "weapon", l = 45, s = { "mp5", "heal" }, line = "mana", src = "ench" },

    -- Special
    { id = 8410,  n = "R.O.I.D.S.",                   c = "special", l = 45, s = { "str" }, line = "str", src = "quest", where = "Blasted Lands", avail = 45 },
    { id = 8411,  n = "Lung Juice Cocktail",          c = "special", l = 45, s = { "sta" }, line = "sta", src = "quest", where = "Blasted Lands", avail = 45 },
    { id = 8412,  n = "Ground Scorpok Assay",         c = "special", l = 45, s = { "agi" }, line = "agi", src = "quest", where = "Blasted Lands", avail = 45 },
    { id = 8423,  n = "Cerebral Cortex Compound",     c = "special", l = 45, s = { "int" }, line = "int", src = "quest", where = "Blasted Lands", avail = 45 },
    { id = 8424,  n = "Gizzard Gum",                  c = "special", l = 45, s = { "spi" }, line = "spi", src = "quest", where = "Blasted Lands", avail = 45 },
    { id = 12451, n = "Juju Power",                   c = "special", l = 55, s = { "str" }, line = "juju_str", src = "quest", where = "Winterspring", avail = 55 },
    { id = 12460, n = "Juju Might",                   c = "special", l = 55, s = { "ap" },  line = "ap",  src = "quest", where = "Winterspring", avail = 55 },
    { id = 12820, n = "Winterfall Firewater",         c = "special", l = 55, s = { "ap" },  line = "ap",  src = "drop", where = "Winterfall furbolgs", avail = 55 },
}

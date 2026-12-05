-- Gear enhancements (items) and enchanter services (spells).
-- Enchant levels are a suggestion (when the enchant is worth paying for),
-- not a game requirement; the list shows them as "~Level".
local _, ns = ...

local SHIELD = { WARRIOR = true, PALADIN = true, SHAMAN = true }

local function add(t) ns.items[#ns.items + 1] = t end

-- Items ---------------------------------------------------------------------
local gear = {
    { 2304,  "Light Armor Kit",        1,  "kit",   "kit",    "lw" },
    { 2313,  "Medium Armor Kit",       10, "kit",   "kit",    "lw" },
    { 4265,  "Heavy Armor Kit",        20, "kit",   "kit",    "lw" },
    { 8173,  "Thick Armor Kit",        30, "kit",   "kit",    "lw" },
    { 15564, "Rugged Armor Kit",       40, "kit",   "kit",    "lw" },
    { 6042,  "Iron Shield Spike",      25, "spike", "spike",  "bs", SHIELD },
    { 7967,  "Mithril Shield Spike",   40, "spike", "spike",  "bs", SHIELD },
    { 12645, "Thorium Shield Spike",   50, "spike", "spike",  "bs", SHIELD },
    { 6043,  "Iron Counterweight",     25, "stone", "counterweight", "bs" },
    { 7969,  "Mithril Spurs",          40, "speed", "spurs",  "bs" },
    { 4405,  "Crude Scope",            5,  "scope", "scope",  "eng" },
    { 4406,  "Standard Scope",         15, "scope", "scope",  "eng" },
    { 4407,  "Accurate Scope",         25, "scope", "scope",  "eng" },
    { 10546, "Deadly Scope",           40, "scope", "scope",  "eng" },
    { 10548, "Sniper Scope",           50, "scope", "scope",  "eng" },
}
for _, g in ipairs(gear) do
    add({ id = g[1], n = g[2], c = "gear", l = g[3], s = { g[4] }, line = g[5], src = g[6], classes = g[7] })
end

-- Enchants: { spellID, slot, name, suggested level, stat tags, line, classes }
local enchants = {
    -- One-hand / any weapon
    { 7788,  "Weapon", "Minor Striking",    5,  { "stone" }, "w_dmg" },
    { 13503, "Weapon", "Lesser Striking",   15, { "stone" }, "w_dmg" },
    { 13693, "Weapon", "Striking",          25, { "stone" }, "w_dmg" },
    { 13943, "Weapon", "Greater Striking",  35, { "stone" }, "w_dmg" },
    { 20031, "Weapon", "Superior Striking", 45, { "stone" }, "w_dmg" },
    { 13898, "Weapon", "Fiery Weapon",      40, { "stone" }, "w_proc" },
    { 20034, "Weapon", "Crusader",          50, { "str", "stone" }, "w_proc" },
    { 23800, "Weapon", "Agility",           55, { "agi" },   "w_agi" },
    { 23799, "Weapon", "Strength",          55, { "str" },   "w_str" },
    { 22749, "Weapon", "Spell Power",       55, { "sp" },    "w_sp" },
    { 22750, "Weapon", "Healing Power",     55, { "heal" },  "w_heal" },
    { 23804, "Weapon", "Mighty Intellect",  55, { "int" },   "w_int" },
    { 23803, "Weapon", "Mighty Spirit",     55, { "spi" },   "w_spi" },
    -- Two-hand
    { 7745,  "2H Weapon", "Minor Impact",    5,  { "stone" }, "2h_dmg" },
    { 13529, "2H Weapon", "Lesser Impact",   15, { "stone" }, "2h_dmg" },
    { 13695, "2H Weapon", "Impact",          25, { "stone" }, "2h_dmg" },
    { 13937, "2H Weapon", "Greater Impact",  35, { "stone" }, "2h_dmg" },
    { 20030, "2H Weapon", "Superior Impact", 45, { "stone" }, "2h_dmg" },
    { 7793,  "2H Weapon", "Lesser Intellect", 15, { "int" },  "2h_int" },
    { 20036, "2H Weapon", "Major Intellect", 55, { "int" },   "2h_int" },
    { 20035, "2H Weapon", "Major Spirit",    55, { "spi" },   "2h_spi" },
    -- Chest
    { 7420,  "Chest", "Inferior Stamina",    5,  { "sta" }, "c_sta" },
    { 7748,  "Chest", "Lesser Stamina",   15, { "sta" }, "c_sta" },
    { 7857,  "Chest", "Stamina",          25, { "sta" }, "c_sta" },
    { 13640, "Chest", "Greater Stamina",  35, { "sta" }, "c_sta" },
    { 13858, "Chest", "Superior Stamina", 45, { "sta" }, "c_sta" },
    { 20026, "Chest", "Major Stamina",    55, { "sta" }, "c_sta" },
    { 7443,  "Chest", "Minor Intellect",      5,  { "int" }, "c_int" },
    { 13663, "Chest", "Greater Intellect",    35, { "int" }, "c_int" },
    { 13917, "Chest", "Superior Intellect",   45, { "int" }, "c_int" },
    { 20028, "Chest", "Major Intellect",      55, { "int" }, "c_int" },
    { 13626, "Chest", "Minor Stats",     20, { "str", "agi", "sta", "int", "spi" }, "c_stats" },
    { 13700, "Chest", "Lesser Stats",    30, { "str", "agi", "sta", "int", "spi" }, "c_stats" },
    { 13941, "Chest", "Stats",           40, { "str", "agi", "sta", "int", "spi" }, "c_stats" },
    { 20025, "Chest", "Greater Stats",   55, { "str", "agi", "sta", "int", "spi" }, "c_stats" },
    -- Cloak
    { 13419, "Cloak", "Minor Agility",    15, { "agi" },   "cl_agi" },
    { 13882, "Cloak", "Lesser Agility",   30, { "agi" },   "cl_agi" },
    { 7771,  "Cloak", "Minor Protection", 5,  { "armor" }, "cl_armor" },
    { 13635, "Cloak", "Defense",          25, { "armor" }, "cl_armor" },
    { 13746, "Cloak", "Greater Defense",  35, { "armor" }, "cl_armor" },
    { 20015, "Cloak", "Superior Defense", 50, { "armor" }, "cl_armor" },
    -- Bracer
    { 7782,  "Bracer", "Minor Strength",    5,  { "str" }, "br_str" },
    { 13536, "Bracer", "Lesser Strength",   20, { "str" }, "br_str" },
    { 13661, "Bracer", "Strength",          30, { "str" }, "br_str" },
    { 13939, "Bracer", "Greater Strength",  40, { "str" }, "br_str" },
    { 20010, "Bracer", "Superior Strength", 50, { "str" }, "br_str" },
    { 7457,  "Bracer", "Minor Stamina",     5,  { "sta" }, "br_sta" },
    { 13501, "Bracer", "Lesser Stamina",    20, { "sta" }, "br_sta" },
    { 13648, "Bracer", "Stamina",           30, { "sta" }, "br_sta" },
    { 13945, "Bracer", "Greater Stamina",   40, { "sta" }, "br_sta" },
    { 20011, "Bracer", "Superior Stamina",  50, { "sta" }, "br_sta" },
    { 13622, "Bracer", "Lesser Intellect",  20, { "int" }, "br_int" },
    { 13822, "Bracer", "Intellect",         35, { "int" }, "br_int" },
    { 20008, "Bracer", "Greater Intellect", 50, { "int" }, "br_int" },
    { 7859,  "Bracer", "Lesser Spirit",     15, { "spi" }, "br_spi" },
    { 13642, "Bracer", "Spirit",            30, { "spi" }, "br_spi" },
    { 13846, "Bracer", "Greater Spirit",    40, { "spi" }, "br_spi" },
    { 20009, "Bracer", "Superior Spirit",   50, { "spi" }, "br_spi" },
    { 23802, "Bracer", "Healing Power",     55, { "heal" }, "br_heal" },
    { 23801, "Bracer", "Mana Regeneration", 55, { "mp5" }, "br_mp5" },
    -- Gloves
    { 13815, "Gloves", "Agility",          35, { "agi" }, "g_agi" },
    { 20012, "Gloves", "Greater Agility",  50, { "agi" }, "g_agi" },
    { 13887, "Gloves", "Strength",         40, { "str" }, "g_str" },
    { 20013, "Gloves", "Greater Strength", 50, { "str" }, "g_str" },
    -- Boots
    { 7867,  "Boots", "Minor Agility",   10, { "agi" },   "b_agi" },
    { 13637, "Boots", "Lesser Agility",  25, { "agi" },   "b_agi" },
    { 13935, "Boots", "Agility",         35, { "agi" },   "b_agi" },
    { 20023, "Boots", "Greater Agility", 50, { "agi" },   "b_agi" },
    { 7863,  "Boots", "Minor Stamina",   10, { "sta" },   "b_sta" },
    { 13644, "Boots", "Lesser Stamina",  25, { "sta" },   "b_sta" },
    { 13836, "Boots", "Stamina",         35, { "sta" },   "b_sta" },
    { 20020, "Boots", "Greater Stamina", 50, { "sta" },   "b_sta" },
    { 13687, "Boots", "Lesser Spirit",   30, { "spi" },   "b_spi" },
    { 20024, "Boots", "Spirit",          50, { "spi" },   "b_spi" },
    { 13890, "Boots", "Minor Speed",     35, { "speed" }, "b_speed" },
    -- Shield
    { 13631, "Shield", "Lesser Stamina",  25, { "sta" }, "s_sta", SHIELD },
    { 13817, "Shield", "Stamina",         35, { "sta" }, "s_sta", SHIELD },
    { 20017, "Shield", "Greater Stamina", 50, { "sta" }, "s_sta", SHIELD },
    { 13485, "Shield", "Lesser Spirit",   25, { "spi" }, "s_spi", SHIELD },
    { 13659, "Shield", "Spirit",          35, { "spi" }, "s_spi", SHIELD },
    { 20016, "Shield", "Superior Spirit",  50, { "spi" }, "s_spi", SHIELD },
}
for _, e in ipairs(enchants) do
    add({
        id = e[1], kind = "spell", n = "Enchant " .. e[2] .. " - " .. e[3],
        c = "enchant", l = e[4], s = e[5], line = e[6], src = "enchanter", classes = e[7],
    })
end

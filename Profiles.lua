local ADDON, ns = ...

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

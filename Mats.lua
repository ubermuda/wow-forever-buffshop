local ADDON, ns = ...

-- What an enchant takes to make (EnchantMats.lua), and buying it: the Mats
-- button on enchant rows and /bshop mats. Bring your own mats to an enchanter,
-- or make it yourself.

local GetItemInfo  = (C_Item and C_Item.GetItemInfo) or GetItemInfo
local GetItemCount = (C_Item and C_Item.GetItemCount) or GetItemCount

-- An item's name and link, asking the client for it when it isn't loaded yet.
function ns.ItemName(id)
    local name, link = GetItemInfo(id)
    if not name and C_Item and C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, id) end
    return name, link
end

-- Forever renamed a few enchants (Mana to Intellect, Health to Stamina): try both.
local function Entry(name)
    local M = ns.ENCHANT_MATS
    if not (M and name) then return end
    return M[name]
        or M[(name:gsub("Intellect$", "Mana"))] or M[(name:gsub("Mana$", "Intellect"))]
        or M[(name:gsub("Stamina$", "Health"))] or M[(name:gsub("Health$", "Stamina"))]
end

-- { spell, formula (itemID or nil), skill, mats = { { id =, n = }, ... } } or nil
local infoCache = {}
function ns.EnchantInfo(name)
    if not name then return end
    local c = infoCache[name]
    if c ~= nil then return c or nil end
    local e = Entry(name)
    if not e then infoCache[name] = false return end
    local t = { spell = e[1], formula = e[2] ~= 0 and e[2] or nil, skill = e[3], mats = {} }
    for i = 4, #e - 1, 2 do t.mats[#t.mats + 1] = { id = e[i], n = e[i + 1] } end
    infoCache[name] = t
    return t
end

local function Label(it, name) return it.enchant or it.n or name or "?" end

-- The reagents of a row's enchant, or nil (not an enchant, or not known).
function ns.MatsFor(it, name)
    if not it or (it.c ~= "enchant" and it.c ~= "heirloom") then return end
    return ns.EnchantInfo(Label(it, name)) or ns.EnchantInfo(name)
end

-- Asks the client for the reagents' names ahead of a tooltip or a search.
function ns.WarmMats(info)
    for _, m in ipairs(info and info.mats or {}) do ns.ItemName(m.id) end
end

-- Each reagent with what you have (bags + bank) and what's left to buy.
-- -> list, number of reagents short, cost of what's short (nil if a price is unknown)
function ns.MatsStatus(info)
    local list, short, total, known = {}, 0, 0, true
    for _, m in ipairs(info.mats) do
        local bags = GetItemCount(m.id) or 0
        local have = GetItemCount(m.id, true) or bags
        local name, link = ns.ItemName(m.id)
        local need = math.max(0, m.n - have)
        local price = ns.Price and ns.Price(m.id)
        if need > 0 then
            short = short + 1
            if price then total = total + price * need else known = false end
        end
        list[#list + 1] = { id = m.id, n = m.n, have = have, need = need, name = name, link = link, price = price }
    end
    return list, short, known and total or nil
end

function ns.PrintMats(it, name)
    local label = Label(it, name)
    local info = ns.MatsFor(it, name)
    if not info then ns.Print("no reagent list for " .. label .. ".") return end
    local list, short, total = ns.MatsStatus(info)
    ns.Print(("reagents for %s%s:"):format(label, info.skill > 0 and (" (Enchanting " .. info.skill .. ")") or ""))
    for _, m in ipairs(list) do
        local state = m.need == 0 and "  |cff20ff20(have)|r"
            or m.have > 0 and ("  (have %d, buy %d)"):format(m.have, m.need) or ""
        print(("   %dx %s%s"):format(m.n, m.link or m.name or ("item " .. m.id), state))
    end
    if short > 0 and total then print("   What you're missing costs about " .. ns.Kit.Money(total) .. ".") end
end

-- Searches the Auction House for the reagents you're short of: all at once in
-- DaylightMogul, otherwise one per click (the default AH searches one name).
-- With the AH closed, prints the shopping list. Returns true, or false + why.
local cursor = {}
function ns.BuyMats(it, name)
    local label = Label(it, name)
    local info = ns.MatsFor(it, name)
    if not info then return false, "BuffShop doesn't know its reagents" end
    local list = ns.MatsStatus(info)
    local want = {}
    for _, m in ipairs(list) do if m.need > 0 then want[#want + 1] = m end end
    if #want == 0 then
        ns.Print("you have every reagent for " .. label .. " (bags and bank).")
        return true
    end
    for _, m in ipairs(want) do
        if not m.name then return false, "reagent names are still loading, try again in a second" end
    end
    if not ns.IsAHOpen() then
        ns.PrintMats(it, name)
        ns.Print("open the Auction House, then click Mats to search for them.")
        return true
    end
    if ns.Mogul() then
        local ids, names = {}, {}
        for _, m in ipairs(want) do ids[#ids + 1] = m.id; names[#names + 1] = m.name end
        local ok, why = ns.SearchItems(ids, names)
        if ok then ns.Print(("searching %d reagent%s for %s in Mogul…"):format(#want, #want > 1 and "s" or "", label)) end
        return ok, why
    end
    local i = cursor[label] or 1
    if i > #want then i = 1 end
    local m = want[i]
    if not ns.SearchAH(m.name) then return false, "open the Auction House first" end
    cursor[label] = i + 1
    ns.Print(("%s, reagent %d of %d: %s, buy %d%s"):format(label, i, #want, m.link or m.name, m.need,
        #want > 1 and ". Click Mats again for the next one." or "."))
    return true
end

-- ---------------------------------------------------------------------------
-- /bshop mats <enchant name, part of it, or a shift-clicked link>
-- ---------------------------------------------------------------------------
function ns.CmdMats(rest)
    rest = (rest or ""):gsub("^%s+", ""):gsub("%s+$", "")
    local linked = rest:match("|h%[(.-)%]|h")
    local want = (linked or rest):gsub("^Formula: ", ""):gsub("^Scroll of ", "")
    if want == "" then
        ns.Print("usage: /bshop mats <enchant name or part of it>, e.g. /bshop mats crusader")
        return
    end
    local exact = Entry(want) and want
    local hits = {}
    if not exact then
        local low = want:lower()
        for n in pairs(ns.ENCHANT_MATS or {}) do
            if n:lower():find(low, 1, true) then hits[#hits + 1] = n end
        end
        table.sort(hits)
        if #hits == 1 then exact = hits[1] end
        -- "crusader" means Crusader, not Grand Crusader: a whole name after the dash wins.
        if not exact then
            local whole = {}
            for _, n in ipairs(hits) do
                if (n:match(" %- (.+)$") or ""):lower() == low then whole[#whole + 1] = n end
            end
            if #whole == 1 then exact = whole[1] end
        end
    end
    if not exact then
        if #hits == 0 then ns.Print("no enchant matches \"" .. want .. "\".") return end
        ns.Print(("%d enchants match, be more precise:"):format(#hits))
        for i = 1, math.min(10, #hits) do print("   " .. hits[i]) end
        if #hits > 10 then print(("   …and %d more"):format(#hits - 10)) end
        return
    end
    local it = { c = "enchant", n = exact }
    ns.WarmMats(ns.EnchantInfo(exact))
    if ns.IsAHOpen() then
        local ok, why = ns.BuyMats(it)
        if not ok then ns.Print("couldn't search: " .. tostring(why) .. ".") end
    else
        ns.PrintMats(it)
    end
end

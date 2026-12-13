local ADDON, ns = ...

-- Auction House, prices and merchants: DaylightMogul, Daylight UI's Auction
-- House, Auctionator and the default AH frames. Every call into another addon
-- is guarded: their APIs can change in any update.

function ns.AHPrice(id)
    if Auctionator and Auctionator.API and Auctionator.API.v1 and Auctionator.API.v1.GetAuctionPriceByItemID then
        local ok, price = pcall(Auctionator.API.v1.GetAuctionPriceByItemID, ADDON, id)
        if ok then return price end
    end
end

-- ---------------------------------------------------------------------------
-- Auction House / merchant
-- ---------------------------------------------------------------------------
-- DaylightMogul's market price, then Daylight UI's Auction House, then Auctionator.
-- -> price (copper), seenAt, source name; nil when nobody knows.
function ns.Price(id)
    local mogul = ns.Mogul and ns.Mogul()
    if mogul and mogul.PriceInfo then
        local ok, price, seenAt = pcall(mogul.PriceInfo, id)
        if ok and type(price) == "number" then return price, seenAt, "DaylightMogul" end
    elseif mogul and mogul.Price then
        local ok, price = pcall(mogul.Price, id)
        if ok and type(price) == "number" then return price, nil, "DaylightMogul" end
    end
    local ap = DaylightUI and DaylightUI.AuctionPrices
    if type(ap) == "table" then
        local ok, price, seenAt
        if ap.Shown then ok, price, seenAt = pcall(ap.Shown, id) end
        if not (ok and type(price) == "number") and ap.Item then ok, price, seenAt = pcall(ap.Item, id) end
        if ok and type(price) == "number" then return price, seenAt, "Daylight UI" end
    end
    local p = ns.AHPrice(id)
    if type(p) == "number" then return p, nil, "Auctionator" end
end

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
        if it and it.c == "enchant" and ns.RecipeFor then
            local fid, fname = ns.RecipeFor(it, names[i])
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

function ns.ScanMerchant()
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

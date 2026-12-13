local ADDON, ns = ...

-- BuffShop's picks at a vendor: Daylight UI's vendor shelf marks them (a dot
-- in the accent and the name in the accent color), and DaylightMogul's vendor
-- window gets a "BuffShop picks" chip that shows only them. Both through the
-- public APIs (DaylightUI.API, DaylightMogul.API); without them, nothing here runs.

local Kit = ns.Kit

-- Items on the list for the current view, cached for a moment: the shelf asks
-- once per tile.
local picks, pickedAt = {}, -100
function ns.Picks()
    local now = GetTime()
    if now - pickedAt < 2 then return picks end
    pickedAt = now
    picks = {}
    if not (ns.view and ns.view.class) then return picks end
    local ok, sections = pcall(ns.Compute)
    if ok and type(sections) == "table" then
        for _, sec in ipairs(sections) do
            for _, r in ipairs(sec.rows or {}) do
                if not r.upcoming and r.st and not r.st.spell and r.it and r.it.id then picks[r.it.id] = true end
            end
        end
    end
    return picks
end

function ns.ForgetPicks() pickedAt = -100 end

-- ---------------------------------------------------------------------------
-- Daylight UI's vendor shelf (and DaylightMogul's, which hands its tiles over
-- as the same "shoptile" frames)
-- ---------------------------------------------------------------------------
local dots = setmetatable({}, { __mode = "k" })

local function Dot(tile, A)
    local d = dots[tile]
    if d then return d end
    local holder = Kit.Try(A.Attach, tile)
    if not holder then return nil end
    d = holder:CreateTexture(nil, "OVERLAY")
    d:SetSize(8, 8)
    d:SetPoint("TOPRIGHT", -4, -4)
    local round = A.Media and Kit.Try(A.Media, "ui-round.png")
    if round then d:SetTexture(round) else d:SetColorTexture(1, 1, 1, 1) end
    d:Hide()
    dots[tile] = d
    return d
end

local function PaintTile(tile)
    local A = Kit.API()
    if not A then return end
    local tab, _, itemID = Kit.Try(A.ShopItem, tile)
    local on = BuffShopDB and BuffShopDB.vendorMarks and tab == "buy" and itemID and ns.Picks()[itemID]
    local d = Dot(tile, A)
    if d then
        if on then d:SetVertexColor(Kit.Accent()); d:Show() else d:Hide() end
    end
    if on then
        local name = Kit.Try(A.GetPart, tile, "name")
        if name then name:SetTextColor(Kit.Accent()) end
    end
end

-- Asks both shelves to fill again (a setting or the list changed).
function ns.RefreshShelves()
    ns.ForgetPicks()
    local A = Kit.API()
    if A and A.RefreshShop then Kit.Try(A.RefreshShop) end
    local mogul = Kit.Mogul(7)
    if mogul and mogul.Vendor and mogul.Vendor.Refresh then Kit.Try(mogul.Vendor.Refresh) end
end

local function Start()
    local A = Kit.API()
    if A and A.On then
        Kit.Try(A.On, "FrameStyled", function(kind, tile) if kind == "shoptile" then PaintTile(tile) end end, ADDON)
        Kit.Try(A.On, "FrameRemoved", function(kind, tile) if kind == "shoptile" and dots[tile] then dots[tile]:Hide() end end, ADDON)
    end
    local mogul = Kit.Mogul(7)
    if mogul and mogul.Vendor and mogul.Vendor.AddChip then
        Kit.Try(mogul.Vendor.AddChip, "buffshop", "BuffShop picks", function(item)
            return type(item) == "table" and item.itemID and ns.Picks()[item.itemID] == true or false
        end)
    end
end

local ev = CreateFrame("Frame")
ev:RegisterEvent("PLAYER_LOGIN")
ev:RegisterEvent("MERCHANT_SHOW")
ev:SetScript("OnEvent", function(_, event)
    if event == "PLAYER_LOGIN" then Start() else ns.ForgetPicks() end
end)

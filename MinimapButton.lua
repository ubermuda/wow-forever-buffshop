local ADDON, ns = ...

-- Minimap button. Uses LibDBIcon when another addon has loaded it (so button
-- collectors pick it up), else draws its own. Also offers a LibDataBroker
-- launcher when that library is around (Daylight UI's data texts take it).

local ICON = "Interface\\Icons\\INV_Potion_32"
local button

local function OnClick(_, mouse)
    if mouse == "RightButton" then
        ns.ResetView()
        ns.Show()
        ns.QueueRefresh()
    else
        ns.Toggle()
    end
end

local function FillTooltip(tt)
    tt:AddLine("BuffShop")
    tt:AddLine("Click: open or close", 1, 1, 1)
    tt:AddLine("Right-click: show my character", 1, 1, 1)
    if not ns.usingDBIcon then tt:AddLine("Drag: move around the minimap", 1, 1, 1) end
end

-- ---------------------------------------------------------------------------
-- Own button
-- ---------------------------------------------------------------------------
local atan2 = math.atan2 or atan2

local function Place()
    local angle = math.rad(BuffShopDB.minimap.minimapPos or 210)
    local x, y = math.cos(angle), math.sin(angle)
    local w = Minimap:GetWidth() / 2 + 6
    local h = Minimap:GetHeight() / 2 + 6
    local shape = GetMinimapShape and GetMinimapShape() or "ROUND"
    if shape == "ROUND" then
        x, y = x * w, y * h
    else
        -- Square-ish maps: slide along the edge instead of the circle.
        local m = math.max(math.abs(x), math.abs(y))
        x, y = x / m * w, y / m * h
    end
    button:ClearAllPoints()
    button:SetPoint("CENTER", Minimap, "CENTER", x, y)
end

local function OnDragUpdate()
    local mx, my = Minimap:GetCenter()
    local scale = Minimap:GetEffectiveScale()
    local cx, cy = GetCursorPosition()
    cx, cy = cx / scale, cy / scale
    BuffShopDB.minimap.minimapPos = math.deg(atan2(cy - my, cx - mx)) % 360
    Place()
end

local function CreateOwnButton()
    button = CreateFrame("Button", "BuffShopMinimapButton", Minimap)
    button:SetSize(31, 31)
    button:SetFrameStrata("MEDIUM")
    button:SetFrameLevel(Minimap:GetFrameLevel() + 8)
    button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    button:RegisterForDrag("LeftButton")
    button:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")

    local bg = button:CreateTexture(nil, "BACKGROUND")
    bg:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
    bg:SetSize(20, 20)
    bg:SetPoint("TOPLEFT", 7, -5)

    local icon = button:CreateTexture(nil, "ARTWORK")
    icon:SetTexture(ICON)
    icon:SetSize(17, 17)
    icon:SetPoint("TOPLEFT", 7, -6)
    icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)

    local border = button:CreateTexture(nil, "OVERLAY")
    border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
    border:SetSize(53, 53)
    border:SetPoint("TOPLEFT")

    button:SetScript("OnClick", OnClick)
    button:SetScript("OnDragStart", function(self)
        self:LockHighlight()
        self:SetScript("OnUpdate", OnDragUpdate)
    end)
    button:SetScript("OnDragStop", function(self)
        self:UnlockHighlight()
        self:SetScript("OnUpdate", nil)
    end)
    button:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        FillTooltip(GameTooltip)
        GameTooltip:Show()
    end)
    button:SetScript("OnLeave", function() GameTooltip:Hide() end)

    Place()
    if BuffShopDB.minimap.hide then button:Hide() end
end

-- ---------------------------------------------------------------------------
-- Setup and the /bshop minimap toggle
-- ---------------------------------------------------------------------------
local function Setup()
    BuffShopDB.minimap = BuffShopDB.minimap or { minimapPos = 210 }

    local LibStub = _G.LibStub
    local ldb = LibStub and LibStub("LibDataBroker-1.1", true)
    local dbicon = LibStub and LibStub("LibDBIcon-1.0", true)

    local obj
    if ldb then
        obj = ldb:NewDataObject(ADDON, {
            type = "launcher",
            label = "BuffShop",
            icon = ICON,
            OnClick = OnClick,
            OnTooltipShow = FillTooltip,
        })
    end

    if obj and dbicon then
        dbicon:Register(ADDON, obj, BuffShopDB.minimap)
        ns.usingDBIcon = dbicon
    else
        CreateOwnButton()
    end
end

function ns.ToggleMinimapButton()
    local db = BuffShopDB.minimap
    db.hide = not db.hide
    if ns.usingDBIcon then
        if db.hide then ns.usingDBIcon:Hide(ADDON) else ns.usingDBIcon:Show(ADDON) end
    elseif button then
        button:SetShown(not db.hide)
    end
    ns.Print("minimap button " .. (db.hide and "hidden (/bshop minimap to show it again)" or "shown"))
end

local ev = CreateFrame("Frame")
ev:RegisterEvent("PLAYER_LOGIN")
ev:SetScript("OnEvent", function() Setup() end)

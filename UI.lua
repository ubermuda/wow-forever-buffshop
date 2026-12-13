local ADDON, ns = ...

-- Looks like Daylight UI when it's loaded (through its public DaylightUI.API),
-- otherwise falls back to the game's own templates.

local WIDTH, HEIGHT = 540, 580
local ROW_H, HEADER_H = 34, 24
local DESC_DIM = 0.7   -- descriptions: soft white, toned down
local CONTENT_W = WIDTH - 56

local A  -- DaylightUI.API, or nil
local frame, scroll, scrollBar, content, footer, emptyText
local classBtn, levelBox, roleBtn, meBtn, bestSw, upSw, lfBox, chanBtn
local headers, rules, rows = {}, {}, {}
local statsBtn, typesBtn, profileBtn, priceBtn
local lastRows = {}

-- With DaylightMogul: search every item shown at once in Mogul's Search page
-- (that prices them too). Otherwise ask Daylight UI's Auction House.
function ns.PriceAll()
    if ns.Mogul() then
        local ids, names, its = {}, {}, {}
        for _, id in ipairs(lastRows) do
            local name = GetItemInfo and GetItemInfo(id) or (C_Item and C_Item.GetItemInfo and C_Item.GetItemInfo(id))
            if name and #ids < 15 then ids[#ids + 1] = id; names[#names + 1] = name; its[#its + 1] = ns.byId[id] or false end
        end
        if #ids == 0 then return end
        local ok, why = ns.SearchItems(ids, names, its)
        if ok then ns.Print(("searching %d items in Mogul…"):format(#ids) .. (#lastRows > #ids and " (the first 15)" or ""))
        else ns.Print("couldn't search: " .. tostring(why) .. ".") end
        return
    end
    local ap = DaylightUI and DaylightUI.AuctionPrices
    if not (ap and ap.Request) then ns.Print("pricing needs Daylight UI's Auction House.") return end
    if #lastRows == 0 then return end
    local left = #lastRows
    local ok, why = ap.Request(lastRows, function()
        left = left - 1
        ns.QueueRefresh()
        if left == 0 then ns.Print("prices updated.") end
    end)
    if ok == false then ns.Print("open the Auction House first" .. (why and (" (" .. tostring(why) .. ")") or "") .. ".")
    else ns.Print(("looking up %d prices…"):format(#lastRows)) end
end

local function DaylightAPI()
    local api = DaylightUI and DaylightUI.API
    if api and api.major == 1 and (api.minor or 0) >= 18 then return api end
end

-- ---------------------------------------------------------------------------
-- Widget helpers (Daylight UI or plain)
-- ---------------------------------------------------------------------------
local FALLBACK_FONT = {
    title = "GameFontNormalLarge", head = "GameFontNormal", body = "GameFontNormal",
    small = "GameFontHighlightSmall", tiny = "GameFontDisableSmall",
}

local function Txt(parent, size, justify)
    local fs
    if A then
        fs = A.Text(parent, size, justify)
    else
        fs = parent:CreateFontString(nil, "OVERLAY", FALLBACK_FONT[size] or "GameFontNormal")
        if justify then fs:SetJustifyH(justify) end
    end
    return fs
end

local PLAIN_INK = {
    TITLE = { 1, 0.82, 0 }, VALUE = { 1, 1, 1 }, TEXT = { 0.9, 0.9, 0.9 }, LABEL = { 1, 0.82, 0 },
    OFF = { 0.5, 0.5, 0.5 }, GOOD = { 0.2, 1, 0.2 }, WARN = { 1, 0.6, 0.2 }, BAD = { 1, 0.35, 0.35 },
    MONEY = { 1, 1, 1 },
}
local function Ink(key)
    if A then
        local c = A.Colors()[key]
        if c then return c[1], c[2], c[3] end
    end
    local c = PLAIN_INK[key] or PLAIN_INK.TEXT
    return c[1], c[2], c[3]
end
local function InkHex(key)
    local r, g, b = Ink(key)
    return ("|cff%02x%02x%02x"):format(r * 255, g * 255, b * 255)
end
local function Accent()
    if A then return A.Accent() end
    return 1, 0.82, 0
end

local function Btn(parent, text, w, h)
    local b
    if A then
        b = A.Button(parent, text, h)
    else
        b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
        b:SetText(text)
    end
    b:SetSize(w, h)
    return b
end

local function SetLabel(b, text)
    if b.text and b.text.SetText then b.text:SetText(text) else b:SetText(text) end
end

local function LabelFS(b)
    return (b.text and b.text.SetTextColor and b.text) or (b.GetFontString and b:GetFontString())
end

-- An on/off control: c.Set(on), onToggle(on) when the player flips it.
local function Toggle(parent, label, onToggle)
    local c
    if A then
        c = A.Switch(parent)
        c:SetScript("OnClick", function(self)
            self.SetOn(not self.on)
            onToggle(self.on and true or false)
        end)
        function c.Set(on) c.SetOn(on and true or false) end
    else
        c = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
        c:SetSize(24, 24)
        c:SetScript("OnClick", function(self) onToggle(self:GetChecked() and true or false) end)
        function c.Set(on) c:SetChecked(on) end
    end
    local fs = Txt(parent, "small")
    fs:SetText(label)
    fs:SetTextColor(Ink("TEXT"))
    fs:SetPoint("LEFT", c, "RIGHT", 6, 0)
    c.label = fs
    return c
end

local function Box(parent, w, h, opts)
    local e
    if A then
        e = A.Input(parent, { numeric = opts.numeric, maxLetters = opts.maxLetters, justify = opts.justify })
    else
        e = CreateFrame("EditBox", nil, parent, "InputBoxTemplate")
        e:SetAutoFocus(false)
        if opts.numeric then e:SetNumeric(true) end
        if opts.maxLetters then e:SetMaxLetters(opts.maxLetters) end
        if opts.justify then e:SetJustifyH(opts.justify) end
    end
    e:SetSize(w, h)
    e:HookScript("OnEnterPressed", function(self)
        if opts.commit then opts.commit(self) end
        self:ClearFocus()
    end)
    e:HookScript("OnEditFocusLost", function(self) if opts.commit then opts.commit(self) end end)
    e:HookScript("OnEscapePressed", function(self)
        self:ClearFocus()
        if opts.cancel then opts.cancel(self) end
    end)
    return e
end

local function Cycle(list, current, step)
    local idx = 1
    for i, v in ipairs(list) do if v == current then idx = i end end
    idx = ((idx - 1 + step) % #list) + 1
    return list[idx]
end

-- A dropdown: Daylight UI's menu, the game's MenuUtil, the old UIDropDownMenu, or cycling.
local legacyDropDown
local function Dropdown(owner, keys, values, current, onPick)
    if A then
        A.Menu(owner, keys, values, current, onPick, math.max(owner:GetWidth(), 140))
        return
    end
    if MenuUtil and MenuUtil.CreateContextMenu then
        MenuUtil.CreateContextMenu(owner, function(_, root)
            for _, k in ipairs(keys) do
                root:CreateRadio(values[k], function() return current == k end, function() onPick(k) end)
            end
        end)
        return
    end
    if UIDropDownMenu_Initialize and ToggleDropDownMenu then
        legacyDropDown = legacyDropDown or CreateFrame("Frame", "BuffShopDropDown", UIParent, "UIDropDownMenuTemplate")
        UIDropDownMenu_Initialize(legacyDropDown, function(_, level)
            for _, k in ipairs(keys) do
                local info = UIDropDownMenu_CreateInfo()
                info.text = values[k]
                info.checked = current == k
                info.func = function() onPick(k); CloseDropDownMenus() end
                UIDropDownMenu_AddButton(info, level)
            end
        end, "MENU")
        ToggleDropDownMenu(1, nil, legacyDropDown, owner, 0, 0)
        return
    end
    onPick(Cycle(keys, current, 1))
end

local function ClassRGB(class)
    if A and A.ClassColor then
        local r, g, b = A.ClassColor(class)
        if r then return r, g, b end
    end
    local cc = RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
    if cc then return cc.r, cc.g, cc.b end
    return 1, 1, 1
end

local function ClassLabel(class)
    local r, g, b = ClassRGB(class)
    return ("|cff%02x%02x%02x%s|r"):format(r * 255, g * 255, b * 255, ns.ClassName(class))
end

-- ---------------------------------------------------------------------------
-- Money / prices
-- ---------------------------------------------------------------------------
local function Money(copper)
    if not copper then return nil end
    local fmt = (C_CurrencyInfo and C_CurrencyInfo.GetCoinTextureString) or GetCoinTextureString
    if fmt then return fmt(copper) end
    local g, s, c = math.floor(copper / 10000), math.floor(copper / 100) % 100, copper % 100
    if g > 0 then return ("%dg %ds"):format(g, s) end
    if s > 0 then return ("%ds %dc"):format(s, c) end
    return ("%dc"):format(c)
end

-- ---------------------------------------------------------------------------
-- Rows
-- ---------------------------------------------------------------------------
local function ShowTooltip(self)
    if self.hl and A and A.Light then A.Light(self.hl, true) end
    local r = self.data
    if not r then return end
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    if r.st.spell then
        GameTooltip:SetSpellByID(r.it.id)
    else
        GameTooltip:SetHyperlink(r.st.link or ("item:" .. r.it.id))
    end
    GameTooltip:AddLine(" ")
    local src = ns.SOURCES[r.it.src] or ""
    if r.it.where then src = src .. " · " .. r.it.where end
    GameTooltip:AddLine("Source: " .. src, Ink("LABEL"))
    if not r.st.spell then
        local vendors = BuffShopDB.vendors[r.it.id]
        if vendors then
            for npc, zone in pairs(vendors) do
                GameTooltip:AddLine(("Sold by %s (%s)"):format(npc, zone ~= "" and zone or "?"), Ink("GOOD"))
            end
        end
        local price, seenAt, from = ns.Price(r.it.id)
        if price then
            local ago = seenAt and DaylightUI and DaylightUI.AuctionPrices and DaylightUI.AuctionPrices.Ago
                and DaylightUI.AuctionPrices.Ago(seenAt)
            GameTooltip:AddLine(("%s: %s%s"):format(from, Money(price), ago and (" (" .. ago .. " ago)") or ""), Ink("VALUE"))
        end
    end
    local how = ns.Sources and ns.Sources(r.it)
    if how then
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine("Where to get it", Ink("TEXT"))
        for _, l in ipairs(how.lines) do
            local cr, cg, cb = Ink(l[2] or "LABEL")
            GameTooltip:AddLine(l[1], cr, cg, cb, true)
        end
        local rec = ns.RecipeInfo and ns.RecipeInfo(r.it, r.st.name)
        local mine = rec and ns.HasProfession(rec.prof or rec.trainer)
        if rec and not mine then
            GameTooltip:AddLine(("Made by %s, which you don't have."):format(rec.prof or rec.trainer), Ink("OFF"))
        elseif rec and rec.id then
            GameTooltip:AddLine(rec.name .. ": hover the Recipe button for where to get it", Ink("OFF"))
        elseif rec and rec.trainer then
            GameTooltip:AddLine("No recipe item known: " .. rec.trainer .. " trainers most likely teach it.", Ink("OFF"))
        end
        GameTooltip:AddLine(" ")
    end
    if r.alts and #r.alts > 0 then
        local tr, tg, tb = Ink("TEXT")
        GameTooltip:AddLine("Same buff: " .. table.concat(r.alts, ", "), tr, tg, tb, true)
    end
    if r.it.base then
        local bname = ns.ItemName(r.it.base)
        GameTooltip:AddLine(("DIY heirloom: put it on %s (%s, no level requirement)."):format(bname or "the base item", r.it.slot), Ink("GOOD"), true)
        GameTooltip:AddLine("The Base button finds the item; the enchant then carries over from level 1.", Ink("OFF"), true)
        if r.it.note then GameTooltip:AddLine(r.it.note, Ink("WARN"), true) end
    end
    if r.cheaper and #r.cheaper > 0 then
        GameTooltip:AddLine("Cheaper: " .. table.concat(r.cheaper, ", ") .. " (turn off Best only to list them)", Ink("TEXT"), true)
    end
    local mats = ns.MatsFor and ns.MatsFor(r.it, r.st.name)
    if mats then
        local parts = {}
        for _, m in ipairs(mats.mats) do parts[#parts + 1] = m.n .. "x " .. (ns.ItemName(m.id) or ("item " .. m.id)) end
        GameTooltip:AddLine("Mats: " .. table.concat(parts, ", "), Ink("TEXT"), true)
    end
    if r.it.avail then
        GameTooltip:AddLine(("Realistically available from level %d"):format(r.it.avail), Ink("LABEL"))
    end
    if not r.st.spell then
        local n, who = ns.Kit.AltStock(r.it.id)
        if n and n > 0 then GameTooltip:AddLine(("Your other characters have %d: %s"):format(n, table.concat(who, ", ")), Ink("TEXT"), true) end
    end
    if r.active then GameTooltip:AddLine("You have this buff now.", Ink("GOOD")) end
    if r.replaces then GameTooltip:AddLine("Using it replaces: " .. r.replaces, Ink("WARN")) end
    if r.overlaps then
        local wr, wg, wb = Ink("LABEL")
        GameTooltip:AddLine("Doesn't stack with " .. table.concat(r.overlaps, ", ") .. " (same stat: only the stronger counts).", wr, wg, wb, true)
    end
    for _, rule in ipairs(r.rules or {}) do GameTooltip:AddLine(rule, Ink("OFF")) end
    if r.upcoming then GameTooltip:AddLine(("Usable at level %d"):format(r.st.req), Ink("WARN")) end
    if r.st.spell then
        if not r.it.base then GameTooltip:AddLine(("Suggested from level %d"):format(r.st.req), Ink("OFF")) end
    else
        GameTooltip:AddLine(ns.IsAHOpen() and "Click: search the Auction House" or "Open the Auction House, then click to search it", Ink("OFF"))
    end
    if ns.WantsLF(r.it) then
        GameTooltip:AddLine("LF: post \"" .. ns.LFText(r) .. "\" to " .. BuffShopDB.lfChannel, Ink("OFF"))
    end
    GameTooltip:AddLine("Right-click: put an LF message in your chat box", Ink("OFF"))
    GameTooltip:AddLine("Shift-click: link in chat", Ink("OFF"))
    GameTooltip:AddLine(_G.TomTom and "Ctrl-click: where to get it, with a TomTom waypoint" or "Ctrl-click: print where to get it", Ink("OFF"))
    GameTooltip:Show()
end

local function HideTooltip(self)
    if self.hl and A and A.Light then A.Light(self.hl, false) end
    GameTooltip:Hide()
end

local function OnRowClick(self, button)
    local r = self.data
    if not r then return end
    if IsControlKeyDown() and button == "LeftButton" then
        ns.PrintSources(r.it, r.st.name)
        return
    end
    if button == "RightButton" or r.st.spell then
        ChatFrame_OpenChat(ns.LFText(r) .. " ")
        return
    end
    if IsModifiedClick("CHATLINK") and r.st.link then
        ChatEdit_InsertLink(r.st.link)
        return
    end
    local ok, why = ns.SearchItems({ r.it.id }, { r.st.name }, { r.it })
    if not ok then ns.Print("couldn't search for " .. (r.st.link or r.st.name) .. ": " .. tostring(why) .. ".") end
end

local function NewRow()
    local b = CreateFrame("Button", nil, content)
    b:SetSize(CONTENT_W, ROW_H)
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp")

    if A and A.Light then
        b.hl = b:CreateTexture(nil, "BACKGROUND")
        b.hl:SetAllPoints()
        b.hl:SetColorTexture(1, 1, 1, 0.06)
        A.Light(b.hl, false, true)
    else
        local hl = b:CreateTexture(nil, "HIGHLIGHT")
        hl:SetAllPoints()
        hl:SetColorTexture(1, 1, 1, 0.08)
    end

    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetSize(26, 26)
    b.icon:SetPoint("LEFT", 4, 0)
    b.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)

    b.count = Txt(b, "tiny", "RIGHT")
    b.count:SetPoint("BOTTOMRIGHT", b.icon, "BOTTOMRIGHT", 2, -1)

    b.name = Txt(b, "body", "LEFT")
    b.name:SetPoint("TOPLEFT", b.icon, "TOPRIGHT", 8, 2)
    b.name:SetWidth(210)
    b.name:SetWordWrap(false)

    b.desc = Txt(b, "small", "LEFT")
    b.desc:SetPoint("TOPLEFT", b.name, "BOTTOMLEFT", 0, -3)
    b.desc:SetWidth(210)
    b.desc:SetWordWrap(false)

    b.lvl = Txt(b, "small", "RIGHT")
    b.lvl:SetPoint("TOPRIGHT", -4, -4)

    b.src = Txt(b, "tiny", "RIGHT")
    b.src:SetPoint("BOTTOMRIGHT", -4, 4)
    b.src:SetWidth(CONTENT_W - 300)
    b.src:SetWordWrap(false)

    b.lf = Btn(b, "LF", 34, 20)
    b.lf:SetPoint("LEFT", b, "LEFT", 254, 0)
    b.lf:SetScript("OnClick", function(self) local d = self:GetParent().data; if d then ns.SendLF(d) end end)
    b.lf:HookScript("OnEnter", function(self)
        local d = self:GetParent().data
        if not d then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText("Post to " .. BuffShopDB.lfChannel)
        GameTooltip:AddLine(ns.LFText(d), 1, 1, 1, true)
        GameTooltip:Show()
    end)
    b.lf:HookScript("OnLeave", function() GameTooltip:Hide() end)

    b.ah = Btn(b, "AH", 34, 20)
    b.ah:SetScript("OnClick", function(self)
        local d = self:GetParent().data
        if not d then return end
        local ok, why = ns.SearchItems({ d.it.id }, { d.st.name }, { d.it })
        if not ok then ns.Print("couldn't search: " .. tostring(why) .. ".") end
    end)
    b.ah:HookScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        local d = self:GetParent().data
        GameTooltip:SetText(d and d.it.c == "enchant" and "Search the Auction House for the formula" or "Search the Auction House")
        GameTooltip:Show()
    end)
    b.ah:HookScript("OnLeave", function() GameTooltip:Hide() end)

    b.rcp = Btn(b, "Recipe", 50, 20)
    b.rcp:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    b.rcp:SetScript("OnClick", function(self, button)
        local d = self:GetParent().data
        if not d then return end
        if button == "RightButton" then
            local ok, why = ns.SearchRecipe(d.it, d.st.name)
            if not ok then ns.Print("couldn't search for the recipe: " .. tostring(why) .. ".") end
        else
            ns.PrintRecipe(d.it, d.st.name)
        end
    end)
    b.rcp:HookScript("OnEnter", function(self)
        local d = self:GetParent().data
        local rec = d and ns.RecipeInfo(d.it, d.st.name)
        if not rec then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        if rec.id then
            GameTooltip:SetHyperlink("item:" .. rec.id)
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine("Where to get it", Ink("TEXT"))
            for _, l in ipairs(rec.lines) do
                local cr, cg, cb = Ink(l[2] or "LABEL")
                GameTooltip:AddLine(l[1], cr, cg, cb, true)
            end
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine(_G.TomTom and "Click: print this, with a TomTom waypoint" or "Click: print this in chat", Ink("OFF"))
            GameTooltip:AddLine(ns.IsAHOpen() and "Right-click: search the Auction House for it"
                or "Right-click (AH open): search the Auction House for it", Ink("OFF"))
        else
            GameTooltip:SetText("No recipe item known")
            GameTooltip:AddLine(rec.trainer .. " trainers most likely teach it.", 1, 1, 1, true)
        end
        GameTooltip:Show()
    end)
    b.rcp:HookScript("OnLeave", function() GameTooltip:Hide() end)

    -- Mats: an enchant's reagents. Click buys what you're short of, right-click lists them.
    b.mats = Btn(b, "Mats", 42, 20)
    b.mats:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    b.mats:SetScript("OnClick", function(self, button)
        local d = self:GetParent().data
        if not d then return end
        if button == "RightButton" then ns.PrintMats(d.it, d.st.name) return end
        local ok, why = ns.BuyMats(d.it, d.st.name)
        if not ok then ns.Print("couldn't search for the mats: " .. tostring(why) .. ".") end
    end)
    b.mats:HookScript("OnEnter", function(self)
        local d = self:GetParent().data
        local info = d and ns.MatsFor(d.it, d.st.name)
        if not info then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(info.skill > 0 and ("Mats (Enchanting %d)"):format(info.skill) or "Mats")
        local list, short, total = ns.MatsStatus(info)
        for _, m in ipairs(list) do
            local left = ("%dx %s"):format(m.n, m.name or ("item " .. m.id))
            local bits = {}
            if m.need == 0 then bits[1] = "have"
            else
                if m.have > 0 then bits[#bits + 1] = ("have %d"):format(m.have) end
                if m.price then bits[#bits + 1] = Money(m.price) .. " each" end
            end
            local right = table.concat(bits, " · ")
            local lr, lg, lb = Ink(m.need == 0 and "GOOD" or "VALUE")
            local rr, rg, rb = Ink(m.need == 0 and "GOOD" or "TEXT")
            GameTooltip:AddDoubleLine(left, right, lr, lg, lb, rr, rg, rb)
        end
        if short > 0 and total then
            GameTooltip:AddLine(" ")
            GameTooltip:AddDoubleLine("To buy", Money(total), Ink("LABEL"))
        elseif short == 0 then
            GameTooltip:AddLine("You have everything (bags and bank).", Ink("GOOD"))
        end
        if info.formula then
            local fname = ns.ItemName(info.formula)
            GameTooltip:AddLine((fname or "Formula") .. (info.skill > 0 and (" teaches it, at %d."):format(info.skill) or "."), Ink("OFF"), true)
        end
        GameTooltip:AddLine(" ")
        if short > 0 then
            GameTooltip:AddLine(not ns.IsAHOpen() and "Click (AH open): search what you're missing"
                or ns.Mogul() and "Click: search what you're missing, all at once"
                or "Click: search what you're missing, one per click", Ink("OFF"))
        end
        GameTooltip:AddLine("Right-click: list them in chat", Ink("OFF"))
        GameTooltip:Show()
    end)
    b.mats:HookScript("OnLeave", function() GameTooltip:Hide() end)

    -- Base: the low-level item a DIY heirloom enchant goes on.
    b.base = Btn(b, "Base", 42, 20)
    b.base:SetScript("OnClick", function(self)
        local d = self:GetParent().data
        local id = d and d.it.base
        if not id then return end
        local name = ns.ItemName(id)
        if ns.IsAHOpen() and name then
            local ok, why = ns.SearchItems({ id }, { name })
            if not ok then ns.Print("couldn't search: " .. tostring(why) .. ".") end
        else
            ns.PrintSources(ns.BaseItem(id), name or ("item " .. id))
        end
    end)
    b.base:HookScript("OnEnter", function(self)
        local d = self:GetParent().data
        local id = d and d.it.base
        if not id then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetHyperlink("item:" .. id)
        GameTooltip:AddLine(" ")
        local how = ns.Sources and ns.Sources(ns.BaseItem(id))
        if how then
            GameTooltip:AddLine("Where to get it", Ink("TEXT"))
            for _, l in ipairs(how.lines) do
                local cr, cg, cb = Ink(l[2] or "LABEL")
                GameTooltip:AddLine(l[1], cr, cg, cb, true)
            end
            GameTooltip:AddLine(" ")
        end
        GameTooltip:AddLine(ns.IsAHOpen() and "Click: search the Auction House for it"
            or (_G.TomTom and "Click: print where to get it, with a TomTom waypoint" or "Click: print where to get it"), Ink("OFF"))
        GameTooltip:Show()
    end)
    b.base:HookScript("OnLeave", function() GameTooltip:Hide() end)

    b:SetScript("OnEnter", ShowTooltip)
    b:SetScript("OnLeave", HideTooltip)
    b:SetScript("OnClick", OnRowClick)
    return b
end

local function FillRow(b, r)
    b.data = r
    b.icon:SetTexture(r.st.icon)
    b.name:SetText(r.st.name)
    local qc = ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[r.st.quality]
    if r.st.spell or not qc then b.name:SetTextColor(Ink("VALUE")) else b.name:SetTextColor(qc.r, qc.g, qc.b) end

    -- Sub line: the effect. The level only shows (right side) when it's ahead of you.
    if r.it.base then
        local bname = ns.ItemName(r.it.base)
        b.desc:SetText(("on %s · %s"):format(bname or "…", ns.EffectText(r.it)))
    else
        b.desc:SetText(ns.EffectText(r.it))
    end
    local dr, dg, db = Ink("TEXT")
    b.desc:SetTextColor(dr * DESC_DIM, dg * DESC_DIM, db * DESC_DIM)

    -- Top right: the price, when one is known.
    local price = not r.st.spell and ns.Price(r.it.id)
    b.lvl:SetText(price and Money(price) or "")
    b.lvl:SetTextColor(Ink("VALUE"))
    b:SetAlpha(r.upcoming and 0.5 or 1)

    -- Right of the sub line: the level when it's out of reach, else stacking
    -- notes (Active, Replaces X, Same stat as Y), else the source.
    if r.upcoming then
        b.src:SetText((r.st.spell and "~Level %d" or "Level %d"):format(r.st.req))
        b.src:SetTextColor(Ink("WARN"))
    elseif r.active then
        b.src:SetText("Active")
        b.src:SetTextColor(Ink("GOOD"))
    elseif r.replaces then
        b.src:SetText("Replaces " .. r.replaces)
        b.src:SetTextColor(Ink("WARN"))
    elseif r.overlaps then
        local more = #r.overlaps > 1 and (" +" .. (#r.overlaps - 1)) or ""
        b.src:SetText("Same stat as " .. r.overlaps[1] .. more)
        b.src:SetTextColor(Ink("LABEL"))
    elseif r.it.base and select(2, ns.Owned(ns.BaseItem(r.it.base))) + ns.Owned(ns.BaseItem(r.it.base)) > 0 then
        b.src:SetText("Have base")          -- the low-level item is already yours
        b.src:SetTextColor(Ink("GOOD"))
    elseif ns.merchantItems[r.it.id] and not r.st.spell then
        b.src:SetText("Sold here")          -- worth knowing at a vendor
        b.src:SetTextColor(Ink("GOOD"))
    else
        b.src:SetText("")                   -- where it comes from is in the tooltip
    end

    local bags, bank = ns.Owned(r.it)
    if bags + bank > 0 then
        b.count:SetText(bank > 0 and (bags .. "+" .. bank) or tostring(bags))
        b.count:SetTextColor(Ink("VALUE"))
    else
        b.count:SetText("")
    end

    local wantLF = ns.WantsLF(r.it) and not r.upcoming
    local wantAH = ns.IsAHOpen() and (not r.st.spell or r.it.c == "enchant")
    -- The Recipe button only for professions this character has.
    local rec = ns.RecipeInfo and ns.RecipeInfo(r.it, r.st.name)
    local wantRcp = rec ~= nil and ns.HasProfession(rec.prof or rec.trainer)
    local mats = ns.MatsFor and ns.MatsFor(r.it, r.st.name)
    if mats then ns.WarmMats(mats) end
    local wantMats = mats ~= nil and not r.upcoming
    local wantBase = r.it.base ~= nil
    local x = 254
    for _, slot in ipairs({ { b.lf, wantLF, 36 }, { b.ah, wantAH, 36 }, { b.base, wantBase, 44 },
                            { b.mats, wantMats, 44 }, { b.rcp, wantRcp, 52 } }) do
        local btn, want, w = slot[1], slot[2], slot[3]
        btn:ClearAllPoints()
        btn:SetPoint("LEFT", b, "LEFT", x, 0)
        if want then btn:Show(); x = x + w else btn:Hide() end
    end
    -- The sub line on the right never runs under the buttons; with every
    -- button showing there's no room, and the tooltip says the same.
    local room = CONTENT_W - x - 8
    b.src:SetWidth(math.max(1, room))
    b.src:SetShown(room >= 40)
end

-- ---------------------------------------------------------------------------
-- Stats: a multi-select dropdown
-- ---------------------------------------------------------------------------
local function MultiDropdown(owner, keys, values, isOn, toggle)
    if A then
        -- Daylight UI's menu stays open and shows ticks with keepOpen/checked
        -- (what its own option menus of switches use; not in API.md).
        local ok = pcall(A.Menu, owner, keys, values, nil, toggle, math.max(owner:GetWidth(), 160),
            { keepOpen = true, checked = isOn })
        if ok then return end
    end
    if MenuUtil and MenuUtil.CreateContextMenu then
        MenuUtil.CreateContextMenu(owner, function(_, root)
            for _, k in ipairs(keys) do
                root:CreateCheckbox(values[k], function() return isOn(k) end, function()
                    toggle(k)
                    return MenuResponse and MenuResponse.Refresh
                end)
            end
        end)
        return
    end
    if UIDropDownMenu_Initialize and ToggleDropDownMenu then
        legacyDropDown = legacyDropDown or CreateFrame("Frame", "BuffShopDropDown", UIParent, "UIDropDownMenuTemplate")
        UIDropDownMenu_Initialize(legacyDropDown, function(_, level)
            for _, k in ipairs(keys) do
                local info = UIDropDownMenu_CreateInfo()
                info.text = values[k]
                info.isNotRadio = true
                info.keepShownOnClick = true
                info.checked = isOn(k)
                info.func = function() toggle(k) end
                UIDropDownMenu_AddButton(info, level)
            end
        end, "MENU")
        ToggleDropDownMenu(1, nil, legacyDropDown, owner, 0, 0)
    end
end

local function StatsSummary()
    local off = ns.ViewOff()
    local on, total = {}, 0
    for _, k in ipairs(ns.RoleStats(ns.view.role)) do
        total = total + 1
        if not off[k] then on[#on + 1] = ns.CHIP_LABELS[k] or k end
    end
    if #on == 0 then return "None" end
    if #on == total then return "All stats" end
    if #on > 3 then return table.concat(on, ", ", 1, 3) .. (" +%d"):format(#on - 3) end
    return table.concat(on, ", ")
end

local SHORT_TYPE = {
    flask = "Flasks", elixir = "Elixirs", potion = "Potions", food = "Food", drink = "Drinks", scroll = "Scrolls",
    weapon = "Oils & stones", gear = "Upgrades", enchant = "Enchants", heirloom = "Heirlooms", special = "Special", custom = "My items",
}

local function TypesSummary()
    local hidden = ns.HiddenTypes()
    local on, total = {}, 0
    for _, cat in ipairs(ns.CATEGORIES) do
        total = total + 1
        if not hidden[cat.key] then on[#on + 1] = SHORT_TYPE[cat.key] or cat.title end
    end
    if #on == 0 then return "Nothing" end
    if #on == total then return "All types" end
    if #on <= 2 then return table.concat(on, ", ") end
    return ("%d of %d types"):format(#on, total)
end

-- ---------------------------------------------------------------------------
-- Header controls
-- ---------------------------------------------------------------------------
local UpdateControls
UpdateControls = function()
    local v = ns.view
    SetLabel(classBtn, ClassLabel(v.class))
    if not levelBox:HasFocus() then levelBox:SetText(tostring(v.level)) end
    SetLabel(roleBtn, ns.SpecInfo(v.class, v.spec).name)
    bestSw.Set(BuffShopDB.bestOnly)
    upSw.Set(BuffShopDB.upcoming)
    if meBtn.SetOff then meBtn.SetOff(ns.IsOwnView()) elseif ns.IsOwnView() then meBtn:Disable() else meBtn:Enable() end
    if not lfBox:HasFocus() then lfBox:SetText(BuffShopDB.lfTemplate) end
    SetLabel(chanBtn, BuffShopDB.lfChannel)
    local _, profName = ns.Profile()
    SetLabel(profileBtn, "Profile: " .. profName)
    SetLabel(statsBtn, StatsSummary())
    SetLabel(typesBtn, TypesSummary())
end

local function Label(text)
    local fs = Txt(frame, "small")
    fs:SetText(text)
    fs:SetTextColor(Ink("LABEL"))
    return fs
end

-- A small prompt over the window: a question, an optional text box, OK/Cancel.
local dialog
function ns.Ask(question, withInput, onAccept)
    if not dialog then
        dialog = CreateFrame("Frame", nil, frame, (not A and BackdropTemplateMixin) and "BackdropTemplate" or nil)
        dialog:SetSize(320, 120)
        dialog:SetPoint("CENTER", frame, "CENTER", 0, 40)
        dialog:SetFrameStrata("DIALOG")
        dialog:EnableMouse(true)
        if A then
            A.Skin(dialog, { window = true })
        else
            dialog:SetBackdrop({
                bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background",
                edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
                tile = true, tileSize = 32, edgeSize = 32,
                insets = { left = 11, right = 12, top = 12, bottom = 11 },
            })
        end
        dialog.text = Txt(dialog, "body", "CENTER")
        dialog.text:SetPoint("TOP", 0, -18)
        dialog.text:SetWidth(290)
        dialog.box = Box(dialog, 200, 22, { maxLetters = 24 })
        dialog.box:SetPoint("TOP", dialog.text, "BOTTOM", 0, -10)
        dialog.ok = Btn(dialog, OKAY or "OK", 90, 22)
        dialog.ok:SetPoint("BOTTOMRIGHT", dialog, "BOTTOM", -6, 14)
        dialog.cancel = Btn(dialog, CANCEL or "Cancel", 90, 22)
        dialog.cancel:SetPoint("BOTTOMLEFT", dialog, "BOTTOM", 6, 14)
        dialog.cancel:SetScript("OnClick", function() dialog:Hide() end)
        dialog.ok:SetScript("OnClick", function()
            local cb = dialog.onAccept
            local text = dialog.withInput and dialog.box:GetText() or nil
            dialog:Hide()
            if cb then cb(text) end
        end)
        dialog.box:HookScript("OnEnterPressed", function() dialog.ok:Click() end)
    end
    dialog.text:SetText(question)
    dialog.withInput, dialog.onAccept = withInput, onAccept
    dialog.box:SetText("")
    dialog.box:SetShown(withInput and true or false)
    dialog:Show()
    if withInput then dialog.box:SetFocus() end
end

local function CreateMainFrame()
    A = DaylightAPI()

    frame = CreateFrame("Frame", "BuffShopFrame", UIParent, (not A and BackdropTemplateMixin) and "BackdropTemplate" or nil)
    frame:SetSize(WIDTH, HEIGHT)
    frame:SetFrameStrata("HIGH")
    frame:SetToplevel(true)
    frame:SetClampedToScreen(true)
    if A then
        A.Skin(frame, { window = true })
    else
        frame:SetBackdrop({
            bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background",
            edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
            tile = true, tileSize = 32, edgeSize = 32,
            insets = { left = 11, right = 12, top = 12, bottom = 11 },
        })
    end
    frame:EnableMouse(true)
    -- Dragged like any window, its spot saved in BuffShopDB. (Not a Daylight UI
    -- mover: those only move in /dui unlock, which is for HUD pieces.)
    frame:SetMovable(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", function(self) self:StartMoving() end)
    frame:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        self.docked = false
        local point, _, relPoint, x, y = self:GetPoint()
        BuffShopDB.pos = { point, relPoint, x, y }
    end)
    frame:Hide()
    -- Escape closes the window. Not through UISpecialFrames: adding to the
    -- game's list taints it, and Escape after closing the Auction House then
    -- trips a protected call blamed on BuffShop. The key passes through when
    -- the window is closed, and always in combat (keyboard rules).
    frame:EnableKeyboard(true)
    frame:SetPropagateKeyboardInput(true)
    frame:SetScript("OnKeyDown", function(self, key)
        if InCombatLockdown and InCombatLockdown() then return end
        if key == "ESCAPE" and self:IsShown() then
            self:SetPropagateKeyboardInput(false)
            self:Hide()
            C_Timer.After(0, function()
                if not (InCombatLockdown and InCombatLockdown()) then self:SetPropagateKeyboardInput(true) end
            end)
        else
            self:SetPropagateKeyboardInput(true)
        end
    end)

    local title = Txt(frame, "title", "LEFT")
    title:SetPoint("TOPLEFT", 20, -16)
    title:SetText("BuffShop")
    if A then title:SetTextColor(Ink("TITLE")) end

    -- Profile picker, top right. Its prompts are BuffShop's own small dialog:
    -- writing to the game's StaticPopupDialogs taints Escape handling.
    profileBtn = Btn(frame, "", 150, 22)
    profileBtn:SetScript("OnClick", function(self)
        local _, current = ns.Profile()
        local keys, values = {}, {}
        for _, name in ipairs(ns.ProfileNames()) do keys[#keys + 1] = name; values[name] = name end
        keys[#keys + 1] = "__new"; values.__new = "New profile…"
        if #ns.ProfileNames() > 1 then
            keys[#keys + 1] = "__del"; values.__del = ("Delete \"%s\"…"):format(current)
        end
        Dropdown(self, keys, values, current, function(k)
            if k == "__new" then
                ns.Ask("Name for the new profile (it starts as a copy of this one):", true, function(text)
                    local ok, why = ns.NewProfile(text)
                    if not ok then ns.Print("couldn't make that profile: " .. why .. ".") end
                end)
            elseif k == "__del" then
                ns.Ask(("Delete the profile \"%s\"?"):format(current), false, function()
                    local ok, why = ns.DeleteProfile(current)
                    if not ok then ns.Print("couldn't delete it: " .. why .. ".") end
                end)
            else
                ns.SetProfile(k)
            end
        end)
    end)

    local close
    if A then
        close = A.Close(frame, function() frame:Hide() end)
        close:SetPoint("TOPRIGHT", -12, -12)
    else
        close = CreateFrame("Button", nil, frame, "UIPanelCloseButton")
        close:SetPoint("TOPRIGHT", -6, -6)
    end
    profileBtn:SetPoint("RIGHT", close, "LEFT", -10, 0)

    -- Row 1: class / level / my char
    local classLbl = Label("Class")
    classLbl:SetPoint("TOPLEFT", 20, -54)
    classBtn = Btn(frame, "", 116, 22)
    classBtn:SetPoint("LEFT", classLbl, "RIGHT", 8, 0)
    classBtn:SetScript("OnClick", function(self)
        local values = {}
        for _, c in ipairs(ns.CLASSES) do values[c] = ClassLabel(c) end
        Dropdown(self, ns.CLASSES, values, ns.view.class, function(c) ns.SetClass(c) end)
    end)

    local levelLbl = Label("Level")
    levelLbl:SetPoint("LEFT", classBtn, "RIGHT", 16, 0)
    local minus = Btn(frame, "-", 22, 22)
    minus:SetPoint("LEFT", levelLbl, "RIGHT", 8, 0)
    minus:SetScript("OnClick", function() ns.SetLevel(ns.view.level - (IsShiftKeyDown() and 5 or 1)) end)
    levelBox = Box(frame, 36, 22, {
        numeric = true, maxLetters = 2, justify = "CENTER",
        commit = function(self) ns.SetLevel(self:GetText()) end,
        cancel = function() UpdateControls() end,
    })
    levelBox:SetPoint("LEFT", minus, "RIGHT", 4, 0)
    local plus = Btn(frame, "+", 22, 22)
    plus:SetPoint("LEFT", levelBox, "RIGHT", 4, 0)
    plus:SetScript("OnClick", function() ns.SetLevel(ns.view.level + (IsShiftKeyDown() and 5 or 1)) end)

    meBtn = Btn(frame, "My char", 76, 22)
    meBtn:SetPoint("LEFT", plus, "RIGHT", 12, 0)
    meBtn:SetScript("OnClick", function() ns.ResetView(); ns.QueueRefresh() end)

    -- Row 2: role / switches
    local roleLbl = Label("Spec")
    roleLbl:SetPoint("TOPLEFT", 20, -84)
    roleBtn = Btn(frame, "", 140, 22)
    roleBtn:SetPoint("LEFT", roleLbl, "RIGHT", 12, 0)
    roleBtn:SetScript("OnClick", function(self)
        local specs = ns.SPECS[ns.view.class] or {}
        local keys, values = {}, {}
        local detected = ns.view.class == ns.PlayerClass() and ns.PlayerSpec()
        for i, sp in ipairs(specs) do
            keys[#keys + 1] = i
            local label = sp.name
            if detected and (sp.tree or i) == detected.index then label = label .. "  |cff888888(yours)|r" end
            values[i] = label
        end
        Dropdown(self, keys, values, ns.view.spec, function(i) ns.SetSpec(i) end)
    end)

    bestSw = Toggle(frame, "Best only", function(on) BuffShopDB.bestOnly = on; ns.QueueRefresh() end)
    bestSw:SetPoint("LEFT", roleBtn, "RIGHT", 16, 0)
    upSw = Toggle(frame, "Next 5 levels", function(on) BuffShopDB.upcoming = on; ns.QueueRefresh() end)
    upSw:SetPoint("LEFT", bestSw.label, "RIGHT", 16, 0)

    -- Row 3: stats multi-select
    local statsLbl = Label("Stats")
    statsLbl:SetPoint("TOPLEFT", 20, -114)
    statsBtn = Btn(frame, "", 200, 22)
    statsBtn:SetPoint("LEFT", statsLbl, "RIGHT", 10, 0)
    statsBtn:SetScript("OnClick", function(self)
        local keys = ns.RoleStats(ns.view.role)
        local values = {}
        for _, k in ipairs(keys) do values[k] = ns.CHIP_LABELS[k] or k end
        MultiDropdown(self, keys, values,
            function(k) return not ns.ViewOff()[k] end,
            function(k) ns.ToggleStat(k) end)
    end)

    local typesLbl = Label("Show")
    typesLbl:SetPoint("LEFT", statsBtn, "RIGHT", 16, 0)
    typesBtn = Btn(frame, "", 170, 22)
    typesBtn:SetPoint("LEFT", typesLbl, "RIGHT", 10, 0)
    typesBtn:SetScript("OnClick", function(self)
        local keys, values = {}, {}
        for _, cat in ipairs(ns.CATEGORIES) do
            keys[#keys + 1] = cat.key
            values[cat.key] = cat.title
        end
        MultiDropdown(self, keys, values,
            function(k) return not ns.HiddenTypes()[k] end,
            function(k) ns.ToggleType(k) end)
    end)

    -- List
    if A then
        scroll = CreateFrame("ScrollFrame", "BuffShopScroll", frame)
        scroll:SetPoint("TOPLEFT", 16, -144)
        scroll:SetPoint("BOTTOMRIGHT", -24, 66)
        scrollBar = A.Scroll(scroll)
        local rule = A.Rule(frame)
        rule:SetPoint("TOPLEFT", scroll, "TOPLEFT", 0, 4)
        rule:SetPoint("TOPRIGHT", scroll, "TOPRIGHT", 0, 4)
    else
        scroll = CreateFrame("ScrollFrame", "BuffShopScroll", frame, "UIPanelScrollFrameTemplate")
        scroll:SetPoint("TOPLEFT", 18, -144)
        scroll:SetPoint("BOTTOMRIGHT", -38, 66)
    end
    content = CreateFrame("Frame", nil, scroll)
    content:SetSize(CONTENT_W, 1)
    scroll:SetScrollChild(content)

    emptyText = Txt(content, "body")
    emptyText:SetText("Nothing found for this class, spec, level and filters.")
    emptyText:SetTextColor(Ink("OFF"))
    emptyText:SetPoint("TOP", 0, -30)

    -- LF message row
    if A then
        local rule = A.Rule(frame)
        rule:SetPoint("BOTTOMLEFT", 16, 60)
        rule:SetPoint("BOTTOMRIGHT", -16, 60)
    end
    local lfLbl = Label("LF message")
    lfLbl:SetPoint("BOTTOMLEFT", 20, 40)
    lfBox = Box(frame, 230, 22, {
        maxLetters = 200,
        commit = function(self)
            local t = self:GetText()
            if t == "" then t = "LF {item}" end
            if not t:find("{item}") then t = t .. " {item}" end
            BuffShopDB.lfTemplate = t
            self:SetText(t)
        end,
        cancel = function() UpdateControls() end,
    })
    lfBox:SetPoint("LEFT", lfLbl, "RIGHT", 10, 0)
    lfBox:HookScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText("LF message")
        GameTooltip:AddLine("{item} = the item or enchant link, {name} = plain name, {level} = its level", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    lfBox:HookScript("OnLeave", function() GameTooltip:Hide() end)

    chanBtn = Btn(frame, "", 120, 22)
    chanBtn:SetPoint("LEFT", lfBox, "RIGHT", 8, 0)
    chanBtn:SetScript("OnClick", function(self)
        local values = {}
        for _, k in ipairs(ns.LF_CHANNELS) do values[k] = k end
        local keys = ns.LF_CHANNELS
        if not values[BuffShopDB.lfChannel] then
            keys = { BuffShopDB.lfChannel }
            for _, k in ipairs(ns.LF_CHANNELS) do keys[#keys + 1] = k end
            values[BuffShopDB.lfChannel] = BuffShopDB.lfChannel
        end
        Dropdown(self, keys, values, BuffShopDB.lfChannel, function(k)
            BuffShopDB.lfChannel = k
            UpdateControls()
        end)
    end)

    priceBtn = Btn(frame, "Price all", 90, 20)
    priceBtn:SetPoint("BOTTOMRIGHT", -20, 12)
    priceBtn:SetScript("OnClick", function() ns.PriceAll() end)
    priceBtn:HookScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        if ns.Mogul() then
            GameTooltip:SetText("Search everything in the list")
            GameTooltip:AddLine("Opens Mogul's Search page with every item you can use now. It never buys: you still click.", 1, 1, 1, true)
        else
            GameTooltip:SetText("Look up the price of everything in the list")
            GameTooltip:AddLine("Uses Daylight UI's Auction House, behind your own searches.", 1, 1, 1, true)
        end
        GameTooltip:Show()
    end)
    priceBtn:HookScript("OnLeave", function() GameTooltip:Hide() end)

    footer = Txt(frame, "tiny", "LEFT")
    footer:SetTextColor(Ink("OFF"))
    footer:SetPoint("BOTTOMLEFT", 20, 16)
    footer:SetPoint("BOTTOMRIGHT", -120, 16)

    frame:SetScript("OnShow", function() ns.RefreshUI() end)
end

function ns.ResetPosition()
    if not frame then return end
    frame:ClearAllPoints()
    local p = BuffShopDB.pos
    if p then
        frame:SetPoint(p[1], UIParent, p[2], p[3], p[4])
    else
        frame:SetPoint("CENTER")
    end
end

-- ---------------------------------------------------------------------------
-- Refresh
-- ---------------------------------------------------------------------------
function ns.RefreshUI()
    if not frame or not frame:IsShown() then return end
    if not ns.view.class then ns.ResetView() end
    UpdateControls()

    local sections, info = ns.Compute()
    if ns.AnnotateStacking then ns.AnnotateStacking(sections) end
    BuffShopCharDB.collapsed = BuffShopCharDB.collapsed or {}
    local collapsed = BuffShopCharDB.collapsed
    local y, hi, ri = 0, 0, 0
    for _, sec in ipairs(sections) do
        hi = hi + 1
        local h = headers[hi]
        if not h then
            h = CreateFrame("Button", nil, content)
            h:SetSize(CONTENT_W - 8, HEADER_H - 2)
            h.text = Txt(h, "head", "LEFT")
            h.text:SetPoint("LEFT", 0, 0)
            h:SetScript("OnClick", function(self)
                collapsed[self.key] = not collapsed[self.key] or nil
                ns.RefreshUI()
            end)
            h:SetScript("OnEnter", function(self) self.text:SetAlpha(0.8) end)
            h:SetScript("OnLeave", function(self) self.text:SetAlpha(1) end)
            headers[hi] = h
            if A then rules[hi] = A.Rule(content) end
        end
        if y > 0 then y = y + 8 end
        h.key = sec.key
        h:ClearAllPoints()
        h:SetPoint("TOPLEFT", content, "TOPLEFT", 4, -y - 2)
        local folded = collapsed[sec.key]
        h.text:SetText((folded and "+  " or "-  ") .. sec.title .. (folded and ("  (" .. #sec.rows .. ")") or ""))
        h.text:SetTextColor(Accent())
        h:Show()
        if rules[hi] then
            rules[hi]:ClearAllPoints()
            rules[hi]:SetPoint("TOPLEFT", content, "TOPLEFT", 4, -y - HEADER_H + 2)
            rules[hi]:SetPoint("TOPRIGHT", content, "TOPRIGHT", -4, -y - HEADER_H + 2)
            rules[hi]:Show()
        end
        y = y + HEADER_H
        for _, r in ipairs(collapsed[sec.key] and {} or sec.rows) do
            ri = ri + 1
            local b = rows[ri] or NewRow()
            rows[ri] = b
            b:ClearAllPoints()
            b:SetPoint("TOPLEFT", content, "TOPLEFT", 0, -y)
            FillRow(b, r)
            b:Show()
            y = y + ROW_H
        end
    end
    for i = hi + 1, #headers do
        headers[i]:Hide()
        if rules[i] then rules[i]:Hide() end
    end
    for i = ri + 1, #rows do rows[i]:Hide(); rows[i].data = nil end
    content:SetHeight(math.max(y, 1))
    if scrollBar and scrollBar.Update then scrollBar.Update() end
    if ri == 0 and info.pending == 0 then emptyText:Show() else emptyText:Hide() end

    local bits = { ("Level %d %s"):format(ns.view.level, ns.ClassName(ns.view.class)) }
    bits[1] = bits[1] .. " · " .. (ns.ROLES[ns.view.role] or ns.ROLES.str).label
    if info.pending > 0 then bits[#bits + 1] = ("loading %d…"):format(info.pending) end
    if ns.fdbState == "loaded" then bits[#bits + 1] = ("+%d Forever items (ForeverDB)"):format(ns.fdbCount or 0) end
    if info.hidden > 0 then bits[#bits + 1] = ("%d not in this client (/bshop audit)"):format(info.hidden) end
    footer:SetText(table.concat(bits, "  ·  "))
    local ap = DaylightUI and DaylightUI.AuctionPrices
    if ns.IsAHOpen() and (ns.Mogul() or (ap and ap.Request)) then
        SetLabel(priceBtn, ns.Mogul() and "Search all" or "Price all")
        priceBtn:Show()
    else
        priceBtn:Hide()
    end
    lastRows = {}
    for i = 1, ri do
        local d = rows[i].data
        if d and not d.st.spell and not d.upcoming then lastRows[#lastRows + 1] = d.it.id end
    end
end

-- ---------------------------------------------------------------------------
-- Show / hide
-- ---------------------------------------------------------------------------
function ns.Show()
    if ns.LoadForeverDB then ns.LoadForeverDB() end
    if not frame then CreateMainFrame(); ns.ResetPosition() end
    frame:Show()
    ns.RefreshUI()
end

function ns.Toggle()
    if frame and frame:IsShown() then frame:Hide() else ns.Show() end
end

-- Next to Daylight UI's Auction House window when it's up, else the game's.
local function AHAnchor()
    local dl = _G.DaylightUIAuctionHouse
    if dl and dl:IsShown() then return dl end
    if AuctionHouseFrame and AuctionHouseFrame:IsShown() then return AuctionHouseFrame end
    return AuctionFrame
end

function ns.ShowDocked()
    if frame and frame:IsShown() and not frame.docked then return end
    ns.Show()
    if ns.Mogul() then return end   -- Mogul's own window: keep BuffShop where you put it
    -- Daylight UI's window shows a moment after AUCTION_HOUSE_SHOW.
    C_Timer.After(0.1, function()
        local anchor = AHAnchor()
        if anchor and frame:IsShown() then
            frame:ClearAllPoints()
            frame:SetPoint("TOPLEFT", anchor, "TOPRIGHT", 8, 0)
            frame.docked = true
        end
    end)
end

function ns.HideDocked()
    if frame and frame.docked then
        frame:Hide()
        frame.docked = false
        ns.ResetPosition()
    end
end

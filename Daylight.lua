local ADDON, ns = ...

-- Daylight kit: the Daylight UI look and plugin hooks for our addons, through
-- Daylight UI's public API (DaylightUI.API, see its API.md). Every call has a
-- plain fallback, so the addon still works without Daylight UI.
-- Shared by BuffShop, BankTriage and AutoWhisper: keep the copies identical.
-- Kit.VERSION goes up with each change.

local Kit = { VERSION = 1, NEED = { 1, 22 } }
ns.Kit = Kit

-- ---------------------------------------------------------------------------
-- Is Daylight UI here?
-- ---------------------------------------------------------------------------
function Kit.API()
    local dui = rawget(_G, "DaylightUI")
    local A = type(dui) == "table" and dui.API
    if type(A) == "table" and A.major == Kit.NEED[1] and (tonumber(A.minor) or 0) >= Kit.NEED[2] then return A end
end

local me
function Kit.Me()
    if me == nil then
        local A = Kit.API()
        local ok, view = false, nil
        if A and A.For then ok, view = pcall(A.For, ADDON) end
        me = ok and view or false
    end
    return me or nil
end

-- A promised call that may not exist in an older Daylight UI: runs it guarded.
local function Try(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, a, b, c = pcall(fn, ...)
    if ok then return a, b, c end
end
Kit.Try = Try

-- ---------------------------------------------------------------------------
-- Colors and text
-- ---------------------------------------------------------------------------
local PLAIN_INK = {
    TITLE = { 1, 0.82, 0 }, VALUE = { 1, 1, 1 }, TEXT = { 0.9, 0.9, 0.9 }, LABEL = { 1, 0.82, 0 },
    OFF = { 0.5, 0.5, 0.5 }, GOOD = { 0.2, 1, 0.2 }, WARN = { 1, 0.6, 0.2 }, BAD = { 1, 0.35, 0.35 },
    MONEY = { 1, 0.85, 0.4 },
}

function Kit.Ink(key)
    local A = Kit.API()
    if A then
        local colors = Try(A.Colors)
        local c = colors and colors[key]
        if c then return c[1], c[2], c[3] end
    end
    local c = PLAIN_INK[key] or PLAIN_INK.TEXT
    return c[1], c[2], c[3]
end

function Kit.Hex(key)
    local r, g, b = Kit.Ink(key)
    local function byte(v) return math.floor(math.max(0, math.min(1, v)) * 255 + 0.5) end
    return ("|cff%02x%02x%02x"):format(byte(r), byte(g), byte(b))
end

function Kit.Accent()
    local A = Kit.API()
    if A then
        local r, g, b = Try(A.Accent)
        if r then return r, g, b end
    end
    return 1, 0.82, 0
end

local FALLBACK_FONT = {
    title = "GameFontNormalLarge", head = "GameFontNormal", body = "GameFontHighlight",
    small = "GameFontHighlightSmall", tiny = "GameFontDisableSmall",
}

-- size: "tiny" "small" "body" "head" "title"
function Kit.Text(parent, size, justify)
    local A = Kit.API()
    local fs = A and Try(A.Text, parent, size, justify)
    if not fs then
        fs = parent:CreateFontString(nil, "OVERLAY", FALLBACK_FONT[size] or "GameFontNormal")
        if justify then fs:SetJustifyH(justify) end
    end
    return fs
end

function Kit.Money(copper)
    copper = math.floor(tonumber(copper) or 0)
    if GetCoinTextureString then return GetCoinTextureString(copper) end
    local g, s, c = math.floor(copper / 10000), math.floor(copper / 100) % 100, copper % 100
    if g > 0 then return ("%dg %ds"):format(g, s) end
    if s > 0 then return ("%ds %dc"):format(s, c) end
    return ("%dc"):format(c)
end

-- ---------------------------------------------------------------------------
-- Windows and controls
-- ---------------------------------------------------------------------------

-- Template to pass to CreateFrame for a window Kit.Window will dress.
function Kit.WindowTemplate()
    if not Kit.API() and BackdropTemplateMixin then return "BackdropTemplate" end
end

function Kit.Window(frame)
    local A = Kit.API()
    if A and A.Skin and pcall(A.Skin, frame, { window = true }) then return end
    if frame.SetBackdrop then
        frame:SetBackdrop({
            bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background",
            edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
            tile = true, tileSize = 32, edgeSize = 32,
            insets = { left = 11, right = 12, top = 12, bottom = 11 },
        })
    end
end

function Kit.Close(parent, onClick)
    local A = Kit.API()
    local b = A and Try(A.Close, parent, onClick)
    if b then b:SetPoint("TOPRIGHT", -12, -12) return b end
    b = CreateFrame("Button", nil, parent, "UIPanelCloseButton")
    b:SetPoint("TOPRIGHT", -6, -6)
    b:SetScript("OnClick", onClick)
    return b
end

function Kit.Button(parent, text, w, h)
    local A = Kit.API()
    local b = A and Try(A.Button, parent, text, h)
    if not b then
        b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
        b:SetText(text)
    end
    b:SetSize(w, h)
    return b
end

function Kit.SetLabel(b, text)
    if b.text and b.text.SetText then b.text:SetText(text) else b:SetText(text) end
end

-- An on/off control: c.Set(on); onToggle(on) when the player flips it.
function Kit.Switch(parent, onToggle)
    local A = Kit.API()
    local c = A and Try(A.Switch, parent)
    if c and c.SetOn then
        c:SetScript("OnClick", function(self)
            self.SetOn(not self.on)
            onToggle(self.on and true or false)
        end)
        function c.Set(on) c.SetOn(on and true or false) end
        return c
    end
    c = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
    c:SetSize(24, 24)
    c:SetScript("OnClick", function(self) onToggle(self:GetChecked() and true or false) end)
    function c.Set(on) c:SetChecked(on and true or false) end
    return c
end

-- A text box. opts: commit(box), cancel(box), numeric, maxLetters, hint.
function Kit.Input(parent, w, h, opts)
    opts = opts or {}
    local A = Kit.API()
    local e = A and Try(A.Input, parent, { numeric = opts.numeric, maxLetters = opts.maxLetters, hint = opts.hint })
    if not e then
        e = CreateFrame("EditBox", nil, parent, "InputBoxTemplate")
        e:SetAutoFocus(false)
        if opts.numeric then e:SetNumeric(true) end
        if opts.maxLetters then e:SetMaxLetters(opts.maxLetters) end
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

-- A dropdown under owner: keys in order, values[key] shown, onPick(key).
local legacyMenu
function Kit.Menu(owner, keys, values, current, onPick)
    local A = Kit.API()
    if A and A.Menu and pcall(A.Menu, owner, keys, values, current, onPick, math.max(owner:GetWidth(), 140)) then return end
    if MenuUtil and MenuUtil.CreateContextMenu then
        MenuUtil.CreateContextMenu(owner, function(_, root)
            for _, k in ipairs(keys) do
                root:CreateRadio(values[k], function() return current == k end, function() onPick(k) end)
            end
        end)
        return
    end
    if UIDropDownMenu_Initialize and ToggleDropDownMenu then
        legacyMenu = legacyMenu or CreateFrame("Frame", ADDON .. "KitMenu", UIParent, "UIDropDownMenuTemplate")
        UIDropDownMenu_Initialize(legacyMenu, function(_, level)
            for _, k in ipairs(keys) do
                local info = UIDropDownMenu_CreateInfo()
                info.text, info.checked = values[k], current == k
                info.func = function() onPick(k); CloseDropDownMenus() end
                UIDropDownMenu_AddButton(info, level)
            end
        end, "MENU")
        ToggleDropDownMenu(1, nil, legacyMenu, owner, 0, 0)
        return
    end
    -- No menu at all: step to the next value.
    local idx = 1
    for i, k in ipairs(keys) do if k == current then idx = i end end
    onPick(keys[idx % #keys + 1])
end

-- A scrolling area: returns the ScrollFrame and a function to call after refilling it.
function Kit.ScrollFrame(parent, name)
    local A = Kit.API()
    if A and A.Scroll then
        local scroll = CreateFrame("ScrollFrame", name, parent)
        local bar = Try(A.Scroll, scroll)
        if bar then
            return scroll, function() if bar.Update then pcall(bar.Update) end end
        end
        scroll:EnableMouseWheel(true)
        scroll:SetScript("OnMouseWheel", function(self, d)
            self:SetVerticalScroll(math.max(0, math.min(self:GetVerticalScrollRange(), self:GetVerticalScroll() - d * 40)))
        end)
        return scroll, function() end
    end
    local scroll = CreateFrame("ScrollFrame", name, parent, "UIPanelScrollFrameTemplate")
    return scroll, function() end
end

function Kit.Rule(parent)
    local A = Kit.API()
    local r = A and Try(A.Rule, parent)
    if r then return r end
    r = parent:CreateTexture(nil, "ARTWORK")
    r:SetHeight(1)
    r:SetColorTexture(1, 1, 1, 0.08)
    return r
end

-- A faint hover wash on a row; returns the texture.
function Kit.Hover(row)
    local t = row:CreateTexture(nil, "BACKGROUND")
    t:SetAllPoints()
    t:SetColorTexture(1, 1, 1, 0.06)
    t:SetAlpha(0)
    local A = Kit.API()
    local function light(on)
        if A and A.Light and pcall(A.Light, t, on) then return end
        t:SetAlpha(on and 1 or 0)
    end
    row:HookScript("OnEnter", function() light(true) end)
    row:HookScript("OnLeave", function() light(false) end)
    return t
end

-- fn() runs when the player changes Daylight UI's font, accent or colors.
function Kit.OnStyleChanged(fn)
    local A = Kit.API()
    if A and A.On then Try(A.On, "StyleChanged", fn, ADDON) end
end

-- ---------------------------------------------------------------------------
-- Movers: the frame is placed by /dui unlock, saved in the player's profile.
-- ---------------------------------------------------------------------------
-- Returns true when Daylight UI places the frame (then don't drag or save it yourself).
function Kit.Mover(frame, key, label, default, opts)
    local view = Kit.Me()
    if not (view and view.RegisterMover) then return false end
    return Try(view.RegisterMover, frame, key, label, default, opts) == true
end

-- While docked to something, Daylight UI stops placing the mover (true), or starts again (false).
function Kit.SuspendMover(key, on)
    local view = Kit.Me()
    if view and view.SuspendMover then Try(view.SuspendMover, key, on and true or false) end
end

-- ---------------------------------------------------------------------------
-- Plugin and settings page
-- ---------------------------------------------------------------------------
-- spec = {
--   label, short, blurb, desc, color = { r, g, b }, icon,
--   groups = { { label = "Window", settings = { setting... } }... },
-- }
-- setting = { kind = "toggle" | "text" | "choice" | "button", label, desc,
--   get(), set(v),               toggle / text / choice
--   keys = { ... }, values = { key = "Shown" },   choice
--   button = "Text", run(),      button
--   width }                      text box width
-- The values live in the addon's own saved variables (get/set): the page only
-- draws controls for them, so the addon works the same without Daylight UI.

local ROW_PAD = 6

local function BuildRow(row, s)
    local label = Kit.Text(row, "body")
    label:SetPoint("TOPLEFT", 0, -ROW_PAD)
    label:SetText(s.label or "")
    label:SetTextColor(Kit.Ink("VALUE"))

    local control
    if s.kind == "toggle" then
        control = Kit.Switch(row, function(on) s.set(on) end)
    elseif s.kind == "text" then
        control = Kit.Input(row, s.width or 220, 24, {
            commit = function(box) s.set(box:GetText()) end,
            cancel = function(box) box:SetText(s.get() or "") end,
        })
    elseif s.kind == "choice" then
        control = Kit.Button(row, "", s.width or 160, 24)
        control:SetScript("OnClick", function(self)
            Kit.Menu(self, s.keys, s.values, s.get(), function(k)
                s.set(k)
                Kit.SetLabel(self, s.values[k] or tostring(k))
            end)
        end)
    elseif s.kind == "button" then
        control = Kit.Button(row, s.button or s.label, s.width or 160, 24)
        control:SetScript("OnClick", function() s.run() end)
    end
    if control then control:SetPoint("TOPRIGHT", 0, -ROW_PAD) end

    if s.desc then
        local desc = Kit.Text(row, "small")
        desc:SetPoint("TOPLEFT", label, "BOTTOMLEFT", 0, -3)
        desc:SetPoint("RIGHT", control or row, control and "LEFT" or "RIGHT", -16, 0)
        desc:SetJustifyH("LEFT")
        desc:SetWordWrap(true)
        desc:SetText(s.desc)
        desc:SetTextColor(Kit.Ink("TEXT"))
    end

    row.kitSync = function()
        if s.kind == "toggle" then control.Set(s.get())
        elseif s.kind == "text" then
            if not control:HasFocus() then control:SetText(s.get() or "") end
        elseif s.kind == "choice" then
            local v = s.get()
            Kit.SetLabel(control, s.values[v] or tostring(v or ""))
        end
    end
    row.kitSync()
end

local registered = false
function Kit.Plugin(spec)
    local A, dui = Kit.API(), rawget(_G, "DaylightUI")
    if registered or not A or type(dui) ~= "table" or not dui.RegisterPlugin or not dui.RegisterModule then return false end
    local ok = pcall(dui.RegisterPlugin, dui, ADDON, {
        needs = Kit.NEED, short = spec.short, blurb = spec.blurb, color = spec.color, icon = spec.icon,
    })
    if not ok then return false end
    local groups = {}
    for _, g in ipairs(spec.groups or {}) do
        local items = {}
        for _, s in ipairs(g.settings) do
            items[#items + 1] = {
                type = "custom", label = s.label,
                build = function(row) BuildRow(row, s) end,
                update = function(row) if row.kitSync then row.kitSync() end end,
                height = function() return s.desc and 52 or 34 end,
            }
        end
        groups[#groups + 1] = { label = g.label, items = items }
    end
    ok = pcall(dui.RegisterModule, dui, ADDON, {
        plugin = ADDON, label = spec.label, defaults = {},
        options = { pages = { { id = "main", label = spec.label, desc = spec.desc, groups = groups } } },
    })
    registered = ok
    return ok
end

-- Opens the addon's page in Daylight UI's options. False when there's none.
function Kit.OpenSettings()
    local A = Kit.API()
    if registered and A and A.OpenOptions then return Try(A.OpenOptions, ADDON .. ".main") ~= false end
    return false
end

function Kit.RefreshSettings()
    local A = Kit.API()
    if registered and A and A.RefreshOptions and A.IsOptionsShown and Try(A.IsOptionsShown) then Try(A.RefreshOptions) end
end

-- ---------------------------------------------------------------------------
-- DaylightMogul (its public DaylightMogul.API)
-- ---------------------------------------------------------------------------
-- The API table when Mogul 1.<minor> or newer is loaded.
function Kit.Mogul(minor)
    local m = rawget(_G, "DaylightMogul")
    local api = type(m) == "table" and m.API
    local v = type(api) == "table" and api.version
    if type(v) == "table" and v[1] == 1 and (tonumber(v[2]) or 0) >= (minor or 0) then return api end
end

-- How many of an item your other characters hold (bags, bank, mail, on the
-- way) plus the account bank, and a list of "Name 12" strings. nil: no Mogul.
function Kit.AltStock(itemID)
    local api = Kit.Mogul(8)
    if not (api and api.Inventory) then return nil end
    local inv = Try(api.Inventory, itemID)
    if type(inv) ~= "table" then return nil end
    local n, who = 0, {}
    for _, c in ipairs(inv.characters or {}) do
        if not c.you then
            local k = (c.bags or 0) + (c.bank or 0) + (c.mail or 0) + (c.transit or 0)
            if k > 0 then n = n + k; who[#who + 1] = ("%s %d"):format(tostring(c.name), k) end
        end
    end
    if type(inv.account) == "table" and (inv.account.n or 0) > 0 then
        n = n + inv.account.n
        who[#who + 1] = ("account bank %d"):format(inv.account.n)
    end
    return n, who
end

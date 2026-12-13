local ADDON, ns = ...

-- BuffShop's page in Daylight UI's options (General > Plugins > BuffShop).
-- The values stay in BuffShopDB; the window and the slash commands change the
-- same ones, and BuffShop works the same without Daylight UI.

local Kit = ns.Kit

local function Changed()
    ns.QueueRefresh()
    if ns.RefreshShelves then ns.RefreshShelves() end
end

local function Flag(key)
    return function() return BuffShopDB and BuffShopDB[key] end,
           function(v) BuffShopDB[key] = v and true or false; Changed() end
end

local bestGet, bestSet = Flag("bestOnly")
local upGet, upSet = Flag("upcoming")
local ahGet, ahSet = Flag("autoAH")
local vmGet, vmSet = Flag("vendorMarks")

local channels = {}
for _, c in ipairs(ns.LF_CHANNELS or {}) do channels[c] = c end

Kit.Plugin({
    label = "BuffShop",
    short = "Buffs",
    blurb = "The consumables, gear enhancements and enchants worth getting for your level.",
    desc = "What to buy, make or ask for at your class and level: elixirs, food, scrolls, stones, kits and enchants.",
    color = { 0.55, 0.75, 1 },
    groups = {
        { label = "The list", settings = {
            { kind = "toggle", label = "Best only", desc = "Only the best item on each line for your level.", get = bestGet, set = bestSet },
            { kind = "toggle", label = "Coming up", desc = "Also show what you can use in the next few levels, dimmed.", get = upGet, set = upSet },
            { kind = "choice", label = "Elixirs", desc = "Whether elixirs replace each other, or stack one per stat.",
              keys = { "auto", "one", "stat" }, values = { auto = "Learn from my buffs", one = "One at a time", stat = "One per stat" },
              get = function() return BuffShopDB.elixirRuleSet and BuffShopDB.elixirRule or "auto" end,
              set = function(k)
                  if k == "auto" then BuffShopDB.elixirRule, BuffShopDB.elixirRuleSet = nil, nil
                  else BuffShopDB.elixirRule, BuffShopDB.elixirRuleSet = k, true end
                  Changed()
              end },
        } },
        { label = "Shopping", settings = {
            { kind = "toggle", label = "Open at the Auction House", desc = "Show BuffShop beside the Auction House when it opens.", get = ahGet, set = ahSet },
            { kind = "toggle", label = "Mark picks at vendors", desc = "A dot on the vendor's tiles for items on your list. With DaylightMogul, a BuffShop picks chip too.", get = vmGet, set = vmSet },
            { kind = "toggle", label = "Minimap button",
              get = function() return not (BuffShopDB.minimap and BuffShopDB.minimap.hide) end,
              set = function(on)
                  local shown = not (BuffShopDB.minimap and BuffShopDB.minimap.hide)
                  if on ~= shown and ns.ToggleMinimapButton then ns.ToggleMinimapButton() end
              end },
        } },
        { label = "Looking for", settings = {
            { kind = "text", label = "LF message", desc = "What the LF button posts. {item} is the item's link.", width = 220,
              get = function() return BuffShopDB.lfTemplate end,
              set = function(v)
                  v = (v or ""):match("^%s*(.-)%s*$")
                  BuffShopDB.lfTemplate = (v ~= "" and v:find("{item}", 1, true)) and v or "LF {item}"
              end },
            { kind = "choice", label = "LF channel", desc = "Where the LF button posts.", keys = ns.LF_CHANNELS or { "General" }, values = channels,
              get = function() return BuffShopDB.lfChannel end,
              set = function(v) BuffShopDB.lfChannel = v end },
        } },
        { label = "Data", settings = {
            { kind = "toggle", label = "Forever items from ForeverDB", desc = "Add WoW Forever's own consumables when ForeverDB is installed. Takes effect after a /reload.",
              get = function() return BuffShopDB.useForeverDB ~= false end,
              set = function(on) BuffShopDB.useForeverDB = on and nil or false end },
            { kind = "button", label = "Open BuffShop", button = "Open", run = function() ns.Show() end },
            { kind = "button", label = "Reset settings", desc = "Back to the defaults. Learned vendors and items you added stay.", button = "Reset",
              run = function() SlashCmdList.BUFFSHOP("defaults"); Kit.RefreshSettings() end },
        } },
    },
})

local ADDON, ns = ...

-- Slash commands, the catalogue audit and items added with /bshop add.

local GetItemInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo

-- ---------------------------------------------------------------------------
-- Custom items: /bshop add <itemID or link> [category] [stat]
-- ---------------------------------------------------------------------------
local function AddCustom(id, c)
    local it = { id = id, c = c.c, s = { c.s }, line = "custom" .. id, src = "custom", l = 1, custom = true }
    ns.AddItem(it)
end

function ns.LoadCustom()
    for id, c in pairs(BuffShopDB.custom) do
        if not ns.byId[id] then AddCustom(id, c) end
    end
end

local CAT_KEYS = {}
for _, cat in ipairs(ns.CATEGORIES) do CAT_KEYS[cat.key] = true end

local function CmdAdd(rest)
    local id = tonumber(rest:match("item:(%d+)") or rest:match("^(%d+)"))
    local tail = rest:gsub("|c.-|h|r", ""):gsub("^%d+", "")
    local cat, stat = tail:match("^%s*(%S*)%s*(%S*)")
    cat = (cat and cat ~= "") and cat:lower() or "custom"
    stat = (stat and stat ~= "") and stat:lower() or "sta"
    if not id or not CAT_KEYS[cat] or not ns.STAT_LABELS[stat] then
        local stats = {}
        for k in pairs(ns.STAT_LABELS) do stats[#stats + 1] = k end
        table.sort(stats)
        ns.Print("usage: /bshop add <itemID or shift-clicked link> [category] [stat]")
        ns.Print("categories: flask elixir food drink scroll weapon gear enchant special custom")
        ns.Print("stats: " .. table.concat(stats, " "))
        return
    end
    if ns.byId[id] and not ns.byId[id].custom then
        ns.Print("that item is already in the list.")
        return
    end
    BuffShopDB.custom[id] = { c = cat, s = stat }
    for i = #ns.items, 1, -1 do
        if ns.items[i].custom and ns.items[i].id == id then table.remove(ns.items, i) end
    end
    AddCustom(id, BuffShopDB.custom[id])
    ns.Print(("added item %d (%s, %s)."):format(id, cat, ns.STAT_LABELS[stat]))
    ns.QueueRefresh()
end

local function CmdRemove(rest)
    local id = tonumber(rest:match("item:(%d+)") or rest:match("^(%d+)"))
    if not id or not BuffShopDB.custom[id] then ns.Print("not one of your added items.") return end
    BuffShopDB.custom[id] = nil
    for i = #ns.items, 1, -1 do
        if ns.items[i].custom and ns.items[i].id == id then table.remove(ns.items, i) end
    end
    ns.byId[id] = nil
    ns.Print(("removed item %d."):format(id))
    ns.QueueRefresh()
end

local function Audit()
    for _, it in ipairs(ns.items) do
      if not it.auto then
        ns.cache[ns.Key(it)] = nil
        if it.kind ~= "spell" then
            ns.ForgetItemRequest(it.id)
            GetItemInfo(it.id)
            if C_Item and C_Item.RequestLoadItemDataByID then C_Item.RequestLoadItemDataByID(it.id) end
        end
      end
    end
    ns.Print("checking BuffShop's built-in items against the client…")
    C_Timer.After(5, function()
        local ok, bad, missing = 0, {}, {}
        for _, it in ipairs(ns.items) do
          if not it.auto then
            local name
            if it.kind == "spell" then name = ns.SpellInfo(it.id) else name = GetItemInfo(it.id) end
            local what = it.kind == "spell" and "spell " or ""
            if not name then
                missing[#missing + 1] = ("%s (%s%d)"):format(it.n or "?", what, it.id)
            elseif ns.isEnglish and it.n and name ~= it.n then
                bad[#bad + 1] = ("%s%d: expected %s, client says %s"):format(what, it.id, it.n, name)
            else
                ok = ok + 1
            end
          end
        end
        ns.Print(("%d OK, %d name mismatches, %d not found."):format(ok, #bad, #missing))
        for _, s in ipairs(bad) do ns.Print("|cffff8080mismatch|r " .. s) end
        for _, s in ipairs(missing) do ns.Print("|cffffcc00missing|r " .. s) end
        if not ns.isEnglish then ns.Print("Non-English client: name check skipped.") end
        ns.QueueRefresh()
    end)
end

-- ---------------------------------------------------------------------------
-- Slash commands
-- ---------------------------------------------------------------------------
SLASH_BUFFSHOP1 = "/buffshop"
SLASH_BUFFSHOP2 = "/bshop"
SlashCmdList.BUFFSHOP = function(msg)
    local cmd, rest = (msg or ""):match("^(%S*)%s*(.-)$")
    cmd = (cmd or ""):lower()
    if cmd == "audit" then
        Audit()
    elseif cmd == "add" then
        CmdAdd(rest or "")
    elseif cmd == "remove" then
        CmdRemove(rest or "")
    elseif cmd == "mats" then
        ns.CmdMats(rest)
    elseif cmd == "lf" then
        if rest ~= "" then
            BuffShopDB.lfTemplate = rest:find("{item}") and rest or (rest .. " {item}")
            ns.QueueRefresh()
        end
        ns.Print("LF message: " .. BuffShopDB.lfTemplate .. " → " .. BuffShopDB.lfChannel)
    elseif cmd == "channel" and rest ~= "" then
        BuffShopDB.lfChannel = rest
        ns.QueueRefresh()
        ns.Print("LF channel: " .. rest)
    elseif cmd == "minimap" then
        if ns.ToggleMinimapButton then ns.ToggleMinimapButton() end
    elseif cmd == "ah" then
        BuffShopDB.autoAH = not BuffShopDB.autoAH
        ns.Print("open with the Auction House: " .. (BuffShopDB.autoAH and "on" or "off"))
    elseif cmd == "reset" then
        BuffShopDB.pos = nil
        ns.ResetView()
        if ns.ResetPosition then ns.ResetPosition() end
        ns.QueueRefresh()
    elseif cmd == "level" and tonumber(rest) then
        ns.SetLevel(rest)
        if ns.Show then ns.Show() end
    elseif cmd == "profile" then
        if rest == "" then
            local _, name = ns.Profile()
            ns.Print("profile: " .. name .. " (profiles: " .. table.concat(ns.ProfileNames(), ", ") .. ")")
        elseif ns.SetProfile(rest) then
            ns.Print("profile: " .. rest)
        else
            ns.Print("no profile called " .. rest .. ". Profiles: " .. table.concat(ns.ProfileNames(), ", "))
        end
    elseif cmd == "refreshdb" then
        if ns.RefreshForeverDBCopy and ns.RefreshForeverDBCopy(true) then
            ns.Print("BuffShop's copy of ForeverDB is up to date; /reload to use it.")
        else
            ns.Print("ForeverDB isn't installed, or it's turned off in BuffShop's settings.")
        end
    elseif cmd == "options" or cmd == "settings" then
        if not ns.Kit.OpenSettings() then ns.Print("settings need Daylight UI; /bshop help lists the commands.") end
    elseif cmd == "elixirs" then
        if rest == "one" or rest == "stat" then
            BuffShopDB.elixirRule, BuffShopDB.elixirRuleSet = rest, true
            ns.QueueRefresh()
        elseif rest == "auto" then
            BuffShopDB.elixirRule, BuffShopDB.elixirRuleSet = nil, nil
        end
        ns.Print("elixirs: " .. ((BuffShopDB.elixirRule == "one") and "one at a time" or "one per stat")
            .. (BuffShopDB.elixirRuleSet and " (set by you)" or BuffShopDB.elixirRuleLearned and " (learned from your buffs)" or " (default)")
            .. ". /bshop elixirs one|stat|auto")
    elseif cmd == "text" then
        local id = tonumber(rest:match("item:(%d+)") or rest:match("^(%d+)"))
        local it = id and (ns.byId[id] or { id = id })
        if not it then ns.Print("usage: /bshop text <shift-clicked item or item ID>") return end
        local d = ns.FullEffect(it)
        ns.Print(d and ("effect text: " .. d) or "no effect text loaded for that item yet: try again in a moment.")
        if d then ns.Print("reads as: " .. (ns.Concise(d) or "(nothing BuffShop understands)")) end
    elseif cmd == "defaults" then
        ns.ResetSettings(true)
        ns.ResetSettings(false)
        ns.ResetView()
        if ns.ResetPosition then ns.ResetPosition() end
        ns.QueueRefresh()
        ns.Print("settings back to defaults (vendors and your added items kept).")
    elseif cmd == "db" then
        BuffShopDB.useForeverDB = BuffShopDB.useForeverDB == false
        ns.Print("ForeverDB items: " .. (BuffShopDB.useForeverDB and "on" or "off") .. " (takes a /reload)")
    elseif cmd == "spec" then
        ns.InvalidateSpec()
        local spec = ns.PlayerSpec()
        if spec then
            ns.Print(("spec: %s (%d points)"):format(spec.name or ("tree " .. spec.index), spec.points))
        else
            ns.Print("couldn't read your talents (no points spent yet?).")
        end
    elseif cmd == "help" then
        ns.Print("/bshop – toggle window · /bshop level 40 · /bshop add <item> [category] [stat] · /bshop remove <item> · /bshop mats <enchant> (reagents; searches them at the AH) · /bshop lf <message with {item}> · /bshop channel <name> · /bshop audit · /bshop profile <name> · /bshop text <item> · /bshop elixirs one|stat|auto · /bshop defaults · /bshop minimap (show/hide button) · /bshop ah (toggle auto-open at AH) · /bshop options (settings in Daylight UI) · /bshop refreshdb (re-read ForeverDB) · /bshop reset")
    else
        if ns.Toggle then ns.Toggle() end
    end
end

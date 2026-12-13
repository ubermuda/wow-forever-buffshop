local ADDON, ns = ...

-- ---------------------------------------------------------------------------
-- "LF {item}" messages for things you can't buy or make
-- ---------------------------------------------------------------------------
ns.LF_CHANNELS = { "General", "Trade", "LookingForGroup", "SAY", "YELL", "GUILD", "PARTY" }
local LF_COOLDOWN = 15
local SendChat = (C_ChatInfo and C_ChatInfo.SendChatMessage) or SendChatMessage
local lastLF = -LF_COOLDOWN

-- Rows that get the LF button: enchanter services, DIY heirloom enchants and
-- quest/rep-only items.
function ns.WantsLF(it)
    return it.kind == "spell" or it.c == "heirloom" or it.src == "quest" or it.src == "rep"
end

function ns.LFText(r)
    local tpl = BuffShopDB.lfTemplate or "LF {item}"
    local item = r.st.link or r.st.name
    local msg = tpl:gsub("{item}", function() return item end)
                   :gsub("{name}", function() return r.st.name end)
                   :gsub("{level}", function() return tostring(r.st.req) end)
    return msg
end

local function FindChannel(prefix)
    prefix = prefix:lower()
    local list = { GetChannelList() }
    for i = 1, #list do
        if type(list[i]) == "number" and type(list[i + 1]) == "string"
            and list[i + 1]:lower():sub(1, #prefix) == prefix then
            return list[i]
        end
    end
    local id = GetChannelName(prefix)
    if id and id > 0 then return id end
end

-- Must run from a click (public channels need a hardware event).
function ns.SendLF(r)
    local now = GetTime()
    if now - lastLF < LF_COOLDOWN then
        ns.Print(("wait %d s before posting again."):format(math.ceil(LF_COOLDOWN - (now - lastLF))))
        return
    end
    local msg = ns.LFText(r)
    local chan = BuffShopDB.lfChannel or "General"
    local upper = chan:upper()
    if upper == "SAY" or upper == "YELL" or upper == "GUILD" or upper == "PARTY" then
        if upper == "GUILD" and not IsInGuild() then ns.Print("you're not in a guild.") return end
        if upper == "PARTY" and not IsInGroup() then ns.Print("you're not in a group.") return end
        SendChat(msg, upper)
    else
        local id = FindChannel(chan)
        if not id then
            ns.Print(("you're not in a %s channel here. Change it at the bottom of the window."):format(chan))
            return
        end
        SendChat(msg, "CHANNEL", nil, id)
    end
    lastLF = now
end

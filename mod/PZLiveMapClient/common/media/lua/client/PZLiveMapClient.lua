--[[
PZ Live Map - Hide
Adds /hide and /unhide so a player can choose whether they appear on the live map.

Why this is a client mod at all
--------------------------------
The server cannot see chat. Every chat event Lua can subscribe to is client-side
(OnWorldMessage, OnAddMessage, OnAdminMessage, SwitchChatStream,
OnChatWindowInit), and the dedicated server handles chat natively in Java without
exposing it to Lua. Client-to-server messaging runs the other way: client Lua
calls sendClientCommand, and server Lua receives it via Events.OnClientCommand.

So reading a typed "/hide" needs code on the client. That is all this mod does -
it intercepts the message before it is broadcast as chat and forwards it as a
client command instead. The map itself needs nothing installed; without this mod a
player simply cannot hide.

Server side
-----------
The receiver lives in the base-game server Lua heartbeat (PZLiveMap_Server.lua),
not here, so the server needs no mod of its own. This mod carries no server code
and is harmless to leave enabled anywhere.
]]

PZLiveMapClient = PZLiveMapClient or {}

local MODULE = "PZLiveMap"
local HIDDEN_MESSAGES = {
    request = "Requesting to hide you from the live map.",
    requestedShow = "Requesting to show you on the live map again.",
}

--- Local feedback only. Never broadcast: this is a private preference, and
--- telling the server "I am hiding" in open chat would defeat the point.
local function say(text)
    local player = getPlayer()
    if HUDMessage and HUDMessage.new and player then
        HUDMessage.new(player, "", "[PZ Live Map] " .. text, "Info", 4)
        return
    end
    print("[PZLiveMap] " .. text)
end

--- Report what the server confirmed, which is not the same as what we asked
--- for. Written separately so a failure is visible rather than assumed.
local function reportStored(hiddenNow, hiddenTotal)
    if hiddenNow then
        say("You are hidden from the live map.")
    else
        say("You are visible on the live map.")
    end
    if type(hiddenTotal) == "number" and hiddenTotal > 0 then
        say(hiddenTotal .. " player(s) are currently hidden.")
    end
end

local function submit(hidden)
    local player = getPlayer()
    if not player then return end
    sendClientCommand(player, MODULE, "setHidden", { hidden = hidden == true })
end

--- Returns true when the text was one of our commands and has been handled.
local function handleCommand(text)
    if type(text) ~= "string" then return false end
    local trimmed = text:gsub("^%s+", ""):gsub("%s+$", ""):lower()

    if trimmed == "/hide" then
        submit(true)
        say(HIDDEN_MESSAGES.request)
        return true
    end
    if trimmed == "/unhide" then
        submit(false)
        say(HIDDEN_MESSAGES.requestedShow)
        return true
    end
    return false
end

-- ISChat:onCommandEntered() is the one place every chat message passes through,
-- so wrapping it catches "/hide" regardless of which stream was selected and
-- stops it being sent to other players.
local wrapped = false

local function installHook()
    if wrapped then return end
    if not ISChat or not ISChat.onCommandEntered then return end

    local original = ISChat.onCommandEntered

    ISChat.onCommandEntered = function(self, ...)
        local entry = ISChat.instance and ISChat.instance.textEntry
        local text = entry and entry:getText() or nil

        if handleCommand(text) then
            -- Mirror what the original would have done on success: clear the
            -- input and close it. Then return without sending any chat.
            if entry then entry:setText("") end
            if ISChat.instance then
                ISChat.instance:unfocus()
                ISChat.instance.timerTextEntry = 20
            end
            return
        end

        return original(self, ...)
    end

    wrapped = true
    print("[PZLiveMap] /hide and /unhide registered")
end

-- Base-game client Lua loads before mod Lua, so ISChat normally exists already.
-- Installing on OnGameStart as well costs nothing and survives a load-order
-- change, which would otherwise fail silently.
installHook()
Events.OnGameStart.Add(installHook)

local function onServerCommand(module, command, args)
    if module ~= MODULE then return end
    if command ~= "hiddenState" then return end
    if type(args) ~= "table" then return end
    reportStored(args.hidden == true, args.names)
end

Events.OnServerCommand.Add(onServerCommand)

print("[PZLiveMap] client command handler loaded (/hide and /unhide)")

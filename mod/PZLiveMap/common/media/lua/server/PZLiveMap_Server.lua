--[[
PZ Live Map - server heartbeat
Writes online player positions (username, x, y, z, heading) as JSON so the
pz-livemap web server can serve a live map.

The PZ Lua sandbox (Kahlua) doesn't expose raw sockets, so this mod cannot serve
HTTP itself - it only writes the data file. The Go server reads that file and
serves the map.

The file lands in Zomboid/Lua/players.json (getFileWriter resolves relative to
the Zomboid/Lua directory and cannot create subdirectories).

History / why it is written this way:
* An earlier revision did `require "Timestamp"`, which does not exist on a
  dedicated server, so getTimestamp() was nil and every snapshot threw.
  Timestamps now come from os.time().
* Throttling is wall-clock based (os.time) rather than counting ticks, so the
  write rate does not depend on tick rate.
* Events.OnTick does NOT fire while the server is empty when PauseEmpty=true -
  the world is paused and no ticks happen. A write is therefore also done from
  Events.OnServerStarted so the file always exists, and from Events.OnDisconnect
  so that a player leaving is reflected immediately instead of the final
  snapshot with them in it being frozen by the pause.
* Consumers must still treat a stale `updated` as "nobody online". A clean
  disconnect is handled here, but a killed server process or a wiped install
  cannot be, so the client-side staleness guard is the real backstop.

Hiding players
--------------
Server Lua cannot see chat, so /hide and /unhide arrive as a CLIENT COMMAND from
the optional client mod (mod/PZLiveMapClient), received here through
Events.OnClientCommand. The hidden set is persisted to
Zomboid/Lua/pzlivemap_hidden.txt as one username per line, so choices survive a
restart. A hidden player is simply left out of players.json, which means the web
server and both viewers need no knowledge of the feature at all.
]]
--

local PZLiveMap = {}
local WRITE_EVERY_SECONDS = 2
local HIDDEN_FILE = "pzlivemap_hidden.txt"
local HIDDEN_SAVE_EVERY_SECONDS = 10

local lastWriteAt = 0
local lastHiddenSaveAt = 0
local hasLoggedFirstWrite = false
local writeFailures = 0
local tickSeen = false

local hidden = {}      -- username -> true
local hiddenDirty = false

local function safe(fn, fallback)
    local ok, value = pcall(fn)
    if ok and value ~= nil then return value end
    return fallback
end

-- ---------------------------------------------------------------------------
-- hidden list persistence
-- ---------------------------------------------------------------------------

--- One username per line. Deliberately not JSON: the sandbox has no JSON
--- parser, and a line list cannot be corrupted by an odd name.
local function loadHidden()
    hidden = {}
    local reader = getFileReader(HIDDEN_FILE, false)
    if not reader then return end
    while true do
        local line = reader:readLine()
        if not line then break end
        line = line:gsub("%s+$", "")
        if line ~= "" then hidden[line] = true end
    end
    reader:close()

    local n = 0
    for _ in pairs(hidden) do n = n + 1 end
    if n > 0 then
        print("[PZLiveMap] loaded " .. n .. " hidden player(s)")
    end
end

local function saveHidden(force)
    if not hiddenDirty and not force then return end
    local now = os.time()
    if not force and now - lastHiddenSaveAt < HIDDEN_SAVE_EVERY_SECONDS then return end

    local names = {}
    for name in pairs(hidden) do table.insert(names, name) end
    table.sort(names)

    local writer = getFileWriter(HIDDEN_FILE, true, false)
    if not writer then
        print("[PZLiveMap] could not write " .. HIDDEN_FILE)
        return
    end
    writer:write(table.concat(names, "\n"))
    if #names > 0 then writer:write("\n") end
    writer:close()

    hiddenDirty = false
    lastHiddenSaveAt = now
end

local function hiddenCount()
    local n = 0
    for _ in pairs(hidden) do n = n + 1 end
    return n
end

-- ---------------------------------------------------------------------------
-- snapshot
-- ---------------------------------------------------------------------------

local function directionToDegrees(player)
    local dir = safe(function() return player:getDir() end, nil)
    if not dir then return 0 end
    local idx = safe(function() return dir:index() end, 0)
    return idx * 45 -- 8-direction enum -> compass degrees
end

local function encodePlayer(p)
    local username = safe(function() return tostring(p:getUsername()) end, nil)
    if not username then return nil end
    -- Escape the two characters that would corrupt the JSON string.
    username = username:gsub("\\", "\\\\"):gsub('"', '\\"')
    return string.format(
        '{"username":"%s","x":%.2f,"y":%.2f,"z":%.0f,"heading":%d}',
        username,
        safe(function() return p:getX() end, 0),
        safe(function() return p:getY() end, 0),
        safe(function() return p:getZ() end, 0),
        directionToDegrees(p)
    )
end

-- Only players who are actually connected, alive and not hidden are published.
-- A dead player is still "online" in the connection sense but must not draw a
-- marker, a disconnected player must vanish entirely, and a hidden player is
-- omitted here so no downstream component needs to know about hiding.
local function writePlayerSnapshot()
    local entries = {}
    local players = safe(function() return getOnlinePlayers() end, nil)
    if players then
        local n = safe(function() return players:size() end, 0)
        for i = 0, n - 1 do
            local p = safe(function() return players:get(i) end, nil)
            if p and safe(function() return p:isAlive() end, false) then
                local raw = safe(function() return tostring(p:getUsername()) end, nil)
                if raw and not hidden[raw] then
                    local row = encodePlayer(p)
                    if row then table.insert(entries, row) end
                end
            end
        end
    end

    local json = string.format(
        '{"updated":%d,"players":[%s]}',
        os.time(),
        table.concat(entries, ",")
    )

    local writer = getFileWriter("players.json", true, false)
    if not writer then
        writeFailures = writeFailures + 1
        if writeFailures == 1 then
            print("[PZLiveMap] getFileWriter returned nil - cannot write players.json")
        end
        return
    end
    writer:write(json)
    writer:close()
    lastWriteAt = os.time()

    if not hasLoggedFirstWrite then
        hasLoggedFirstWrite = true
        print("[PZLiveMap] first players.json write succeeded, " ..
            #entries .. " player(s) online")
    end
end

-- ---------------------------------------------------------------------------
-- /hide and /unhide
-- ---------------------------------------------------------------------------

--- Received from the client mod. The command carries the player it came from,
--- so the name is taken from that object rather than from the payload - a
--- client cannot hide somebody else by lying about a username.
local function onSetHidden(playerObj, args)
    if not playerObj then return end
    local username = safe(function() return tostring(playerObj:getUsername()) end, nil)
    if not username then return end

    local wanted = args and args.hidden == true

    if wanted then
        hidden[username] = true
    else
        hidden[username] = nil
    end
    hiddenDirty = true
    saveHidden(true)

    print(string.format("[PZLiveMap] %s is now %s on the map",
        username, wanted and "hidden" or "visible"))

    -- Confirm what was actually stored, and rewrite the snapshot at once so the
    -- change is visible immediately rather than on the next tick.
    sendServerCommand(playerObj, "PZLiveMap", "hiddenState", {
        hidden = wanted,
        names = hiddenCount(),
    })
    writePlayerSnapshot()
end

local function onClientCommand(module, command, playerObj, args)
    if module ~= "PZLiveMap" then return end
    if command == "setHidden" then
        local ok, err = pcall(onSetHidden, playerObj, args)
        if not ok then
            print("[PZLiveMap] setHidden failed: " .. tostring(err))
        end
    end
end

-- ---------------------------------------------------------------------------
-- events
-- ---------------------------------------------------------------------------

-- OnDisconnect passes the username. The argument is deliberately ignored: the
-- snapshot is rebuilt from getOnlinePlayers(), which is the authoritative list,
-- so a stale or unexpected argument cannot corrupt the result.
local function onDisconnect()
    local ok, err = pcall(writePlayerSnapshot)
    if not ok then
        print("[PZLiveMap] write on disconnect failed: " .. tostring(err))
    end
end

local function onTick()
    if not tickSeen then
        tickSeen = true
        print("[PZLiveMap] OnTick is firing - live updates active")
    end

    saveHidden(false)

    if os.time() - lastWriteAt < WRITE_EVERY_SECONDS then return end

    local ok, err = pcall(writePlayerSnapshot)
    if not ok then
        print("[PZLiveMap] snapshot write failed: " .. tostring(err))
    end
end

print("[PZLiveMap] server mod loaded, heartbeat starting")
loadHidden()

Events.OnServerStarted.Add(function()
    loadHidden()
    writePlayerSnapshot()
end)
Events.OnDisconnect.Add(onDisconnect)
Events.OnClientCommand.Add(onClientCommand)
Events.OnTick.Add(onTick)

return PZLiveMap

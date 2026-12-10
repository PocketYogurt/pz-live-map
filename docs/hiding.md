# Hiding from the map

A player can choose not to appear on the live map with two chat commands:

```
/hide      stop showing me on the map
/unhide    show me again
```

Nothing else changes — the player still plays normally, still sees the map, and
other players are unaffected.

## Why this needs a client mod

The server cannot see chat. Every chat event Lua can subscribe to is **client
side**:

```
OnWorldMessage   OnCoopServerMessage   OnAdminMessage
OnAddMessage     SwitchChatStream      OnChatWindowInit   OnAlertMessage
```

and the dedicated server handles chat natively in Java without exposing it to Lua.
So there is no server-side hook for a typed message.

Client-to-server messaging runs the other way around:

```
client Lua:  sendClientCommand(player, "PZLiveMap", "setHidden", {hidden=true})
server Lua:  Events.OnClientCommand  ->  function(module, command, player, args)
```

Reading `/hide` therefore needs code on the client. `mod/PZLiveMapClient` is that
code, and all it does is intercept the message before it is broadcast and forward
it as a client command instead.

The **receiver** lives in the base-game server Lua heartbeat, so the server needs
no mod of its own and the feature cannot break the server if the client mod is
missing.

## How it fits together

```
player types /hide
        |
        v
client mod wraps ISChat:onCommandEntered()
        |  (chat message suppressed - never broadcast)
        v
sendClientCommand  "PZLiveMap" / "setHidden" { hidden = true }
        |
        v
Events.OnClientCommand in PZLiveMap_Server.lua
        |  name taken from the sender object, not the payload
        v
hidden[username] = true  ->  pzlivemap_hidden.txt
        |
        v
players.json omits that player  ->  no marker on either view
```

Two details worth noting:

* The username comes from the **player object the command arrived on**, never from
  the payload, so a client cannot hide somebody else by lying about a name.
* The receiver writes the snapshot immediately after a change, so the marker
  disappears at once instead of on the next tick.

## Persistence

Choices survive restarts:

```
<instance>/Zomboid/Lua/pzlivemap_hidden.txt
```

One username per line. Delete the file to un-hide everyone. Kept as a plain line
list rather than JSON because the sandbox has no JSON parser and a line list
cannot be corrupted by an unusual name.

## What the player sees

Private confirmation through `HUDMessage` — never broadcast, because announcing
"I am hiding" in open chat would defeat the purpose:

```
[PZ Live Map] Requesting to hide you from the live map.
[PZ Live Map] You are hidden from the live map.
```

The second line comes from the server confirming what it actually **stored**, not
from the request, so a failure is visible rather than assumed.

## Deployment order

The client mod must be published to the Workshop **before** it is listed in
`Mods=`, or every player is refused at the connect screen. See
[workshop-publishing.md](workshop-publishing.md) for the full sequence.

The server-side receiver can be deployed at any time. Until clients have the mod it
simply never receives a command.

## A note on intent

If the map is public, `/hide` is a genuine player privacy feature rather than a
convenience: it lets someone opt out of being tracked by others. Lead with that
framing in the Workshop description.

If the map is admin-gated, hiding matters much less — worth deciding which one you
are shipping before you publish, because it changes what the mod is *for*.

## Server operators

You can also pre-seed the file, or clear it:

```bash
# hide somebody by hand
echo "SomePlayer" >> <instance>/Zomboid/Lua/pzlivemap_hidden.txt

# un-hide everyone
rm <instance>/Zomboid/Lua/pzlivemap_hidden.txt
```

Takes effect at the next server start, since the list is loaded on boot.

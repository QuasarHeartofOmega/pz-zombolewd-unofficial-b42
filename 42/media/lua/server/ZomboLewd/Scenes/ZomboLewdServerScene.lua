---@diagnostic disable: unnecessary-if
--- Server-authoritative scene relay.
-- The zombie half of any sex scene must be driven HERE (the server owns the
-- zombie and broadcasts its bump animation to every client), so that other
-- players in multiplayer actually see the animation and it does not "rubber
-- band" back to whatever the server thinks the zombie is doing.
local ZombieHandler = require("ZomboLewd/ZomboLewdZombieHandler")

local Scene = {}

--- Push a server command to every connected client.
local function broadcast(command, args)
    if isServer() then
        sendServerCommand(ZomboLewdConfig.CommandName, command, args)
    end
end

--- Find a connected player object by its online id.
function Scene.findPlayerByOnlineId(id)
    if not id then return nil end
    local players = getOnlinePlayers()
    if not players then return nil end
    for i = 0, players:size() - 1 do
        local p = players:get(i)
        if p and p:getOnlineID() == id then
            return p
        end
    end
    return nil
end

--- Find a connected player object by username.
function Scene.findPlayerByUsername(name)
    if not name or name == "" then return nil end
    local players = getOnlinePlayers()
    if not players then return nil end
    for i = 0, players:size() - 1 do
        local p = players:get(i)
        if p and p:getUsername() == name then
            return p
        end
    end
    return nil
end

--- Mount a zombie scene: the server "performs" the animation state so every
-- client (including viewers) renders it, and keeps the zombie subdued.
function Scene.startZombie(requester, args)
    if not isServer() then return end
    local zombie = ZombieHandler.FindByOnlineId(args and args.targetId)
    -- u9: a corpse holding an A-Life necro lease is a valid scene target.
    local zmd = zombie and zombie:getModData()
    local leased = zmd and zmd.zomboLewdNecroLease
    if not zombie or (zombie:isDead() and not leased) then return end

    ZombieHandler.ForceSubdue(zombie)

    local modData = zombie:getModData()
    modData.zomboLewdScene = {
        anim  = args.zombieAnim,
        at    = getTimestampMs(),
        durMs = type(args.durationMs) == "number" and args.durationMs or 30000,
    }
    -- u6: server-visible lease marker for the A-Life dehydrate guard (Tie.lua).
    modData.zomboLewdSceneLease = true

    -- u2: coordinates come from a client. Never move a server entity out of interaction range.
    local rsq = requester and requester:getSquare()
    -- u3: truthy is not a type; a non-number from a client must not throw.
    if rsq and type(args.x) == "number" and type(args.y) == "number" and type(args.z) == "number" then
        local dx, dy = math.abs(args.x - rsq:getX()), math.abs(args.y - rsq:getY())
        if args.z == rsq:getZ() and dx <= 3 and dy <= 3 then
            local sq = getCell():getGridSquare(args.x, args.y, args.z)
            if sq then zombie:setSquare(sq) end
        end
    end

    if args.zombieAnim then
        zombie:setBumpType(args.zombieAnim)
    end

    -- tell every client to mirror the scene on the zombie
    broadcast("SceneStart", {
        kind        = "zombie",
        targetId    = args.targetId,
        zombieAnim  = args.zombieAnim,
        x           = args.x,
        y           = args.y,
        z           = args.z,
    })
end

--- Remove the zombie scene marker and return the zombie to its subdued pose.
function Scene.stopZombie(args)
    if not isServer() then return end
    local zombie = ZombieHandler.FindByOnlineId(args and args.targetId)
    if not zombie then return end

    zombie:getModData().zomboLewdScene = nil
    zombie:getModData().zomboLewdSceneLease = nil
    if zombie:getVariableBoolean("isSubdued") then
        zombie:setBumpType("onback")
    else
        zombie:setVariable("BumpDone", true)
    end

    broadcast("SceneEnd", { kind = "zombie", targetId = args.targetId })
end

-- u9: server-side registry of players currently inside a scene. Entries expire
-- on their own so a crashed client cannot lock a player out forever.
local activePlayers = {}
local PLAYER_SCENE_TTL = 120000
local function sweepPlayers(nowMs)
    for id, e in pairs(activePlayers) do
        if nowMs - (e.at or 0) > (e.durMs or PLAYER_SCENE_TTL) then activePlayers[id] = nil end
    end
end

function Scene.isBusy(player)
    if not player then return false end
    sweepPlayers(getTimestampMs())
    return activePlayers[player:getOnlineID()] ~= nil
end

function Scene.isParticipant(player, args)
    if not player or type(args) ~= "table" then return false end
    local id = player:getOnlineID()
    if args.p1Id == id or args.p2Id == id then return true end
    if activePlayers[id] then return true end
    local name = player:getUsername()
    return name ~= nil and name ~= "" and (args.p1Name == name or args.p2Name == name)
end

--- Broadcast a consensual two-player scene to all clients. Each participant's
-- own client plays its half locally; everyone else just mirrors both actors.
function Scene.startPlayers(requester, partner, animationId)
    if not isServer() then return end
    if not requester or not partner or requester == partner then return end
    if Scene.isBusy(requester) or Scene.isBusy(partner) then return end

    local nowMs = getTimestampMs()
    activePlayers[requester:getOnlineID()] = { at = nowMs, durMs = PLAYER_SCENE_TTL, partner = partner:getOnlineID() }
    activePlayers[partner:getOnlineID()]   = { at = nowMs, durMs = PLAYER_SCENE_TTL, partner = requester:getOnlineID() }

    local sq = requester:getSquare()
    broadcast("SceneStart", {
        kind        = "player",
        p1Id        = requester:getOnlineID(),
        p1Name      = requester:getUsername(),
        p2Id        = partner:getOnlineID(),
        p2Name      = partner:getUsername(),
        animationId = animationId,
        x           = sq and sq:getX() or 0,
        y           = sq and sq:getY() or 0,
        z           = sq and sq:getZ() or 0,
    })
end

--- Broadcast the end of a player-player scene so viewers clear the mirrored
-- bump poses of both participants.
function Scene.endPlayers(args)
    if not isServer() then return end
    -- u9: free both slots; ids are authoritative, names are kept for old clients.
    if args and args.p1Id ~= nil then activePlayers[args.p1Id] = nil end
    if args and args.p2Id ~= nil then activePlayers[args.p2Id] = nil end
    broadcast("SceneEnd", {
        kind   = "player",
        p1Id   = args and args.p1Id,
        p2Id   = args and args.p2Id,
        p1Name = args and args.p1Name,
        p2Name = args and args.p2Name,
    })
end

--- Server-side keep-alive: while a zombie belongs to an active scene, keep its
-- bump animation applied so viewers never lose it to idle resets.
local function onZombieUpdate(zombie)
    if not isServer() then return end
    local md = zombie:getModData()
    -- u3: expire abandoned necro leases (client crashed / never sent NecroEnd).
    local lease = md.zomboLewdNecroLease
    if lease and getTimestampMs() > (lease.untilMs or 0) then
        md.zomboLewdNecroLease = nil
        pcall(zombie.setVariable, zombie, "ZomboLewdNecroScene", false)
        pcall(zombie.setFakeDead, zombie, true)
        pcall(zombie.setUseless, zombie, true)
    end
    local scene = md.zomboLewdScene
    if not (scene and scene.anim) then return end
    -- u3: AnimInProgress is client-only (always false here). The old code
    -- re-set the bump every 700 ms, restarting the one-shot anim from frame 0.
    -- Re-assert ONLY when the pose string was actually lost, and only within
    -- the scene duration window.
    local nowMs = getTimestampMs()
    if nowMs - (scene.at or 0) > (scene.durMs or 30000) then
        md.zomboLewdScene = nil
        md.zomboLewdSceneLease = nil
        return
    end
    if zombie:getBumpType() == scene.anim then return end
    if nowMs - (scene.lastFix or 0) < 700 then return end
    zombie:setBumpType(scene.anim)
    scene.lastFix = nowMs
end

Events.OnZombieUpdate.Add(onZombieUpdate)

return Scene
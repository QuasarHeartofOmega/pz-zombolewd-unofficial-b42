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
    if not zombie or zombie:isDead() then return end

    ZombieHandler.ForceSubdue(zombie)

    local modData = zombie:getModData()
    modData.zomboLewdScene = {
        anim  = args.zombieAnim,
        at    = getTimestampMs(),
    }

    -- u2: coordinates come from a client. Never move a server entity out of interaction range.
    local rsq = requester and requester:getSquare()
    if rsq and args.x and args.y and args.z then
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
    if zombie:getVariableBoolean("isSubdued") then
        zombie:setBumpType("onback")
    else
        zombie:setVariable("BumpDone", true)
    end

    broadcast("SceneEnd", { kind = "zombie", targetId = args.targetId })
end

--- Broadcast a consensual two-player scene to all clients. Each participant's
-- own client plays its half locally; everyone else just mirrors both actors.
function Scene.startPlayers(requester, partner, animationId)
    if not isServer() then return end
    if not requester or not partner or requester == partner then return end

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
    broadcast("SceneEnd", {
        kind   = "player",
        p1Name = args and args.p1Name,
        p2Name = args and args.p2Name,
    })
end

--- Server-side keep-alive: while a zombie belongs to an active scene, keep its
-- bump animation applied so viewers never lose it to idle resets.
local function onZombieUpdate(zombie)
    if not isServer() then return end
    local scene = zombie:getModData().zomboLewdScene
    if not (scene and scene.anim) then return end
    if zombie:getVariableBoolean("AnimInProgress") then return end

    -- применяем не чаще ~700 мс, чтобы не спамить синхронизацией
    if getTimestampMs() - (scene.at or 0) < 700 then return end
    zombie:setBumpType(scene.anim)
    scene.at = getTimestampMs()
end

Events.OnZombieUpdate.Add(onZombieUpdate)

return Scene
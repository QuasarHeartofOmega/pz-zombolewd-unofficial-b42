---@diagnostic disable: unnecessary-if
--- Server-authoritative scene relay.
-- The zombie half of any sex scene must be driven HERE (the server owns the
-- zombie and broadcasts its bump animation to every client), so that other
-- players in multiplayer actually see the animation and it does not "rubber
-- band" back to whatever the server thinks the zombie is doing.
local ZombieHandler = require("ZomboLewd/ZomboLewdZombieHandler")
local ZLCompat = require("ZomboLewd/ZLCompat")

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

-- u10: реестр сцен. activePlayers: onlineId -> sceneKey; scenes: key -> сцена.
local activePlayers = {}
local scenes = {}
local PLAYER_SCENE_TTL = 120000     -- страховка, не «длительность анимации»
local READY_TIMEOUT_MS = 4000

local function sweepScenes(nowMs)
	for key, sc in pairs(scenes) do
		if not sc.go and nowMs - sc.at > READY_TIMEOUT_MS then
			Scene.abort(key, "not_ready")
		elseif nowMs - sc.at > sc.durMs then
			Scene.abort(key, "expired")
		end
	end
end

function Scene.get(key) return scenes[key] end

function Scene.isBusy(player)
	if not player then return false end
	sweepScenes(getTimestampMs())
	return activePlayers[player:getOnlineID()] ~= nil
end

-- единственная точка закрытия: реестр снимается ДО broadcast → повторный SceneEnd игнорируется
local function closeScene(key, aborted, reason)
	local sc = scenes[key]
	if not sc then return end
	scenes[key] = nil
	activePlayers[sc.p1] = nil
	activePlayers[sc.p2] = nil
	broadcast("SceneEnd", {
		kind = "player", key = key,
		p1Id = sc.p1, p2Id = sc.p2, p1Name = sc.p1Name, p2Name = sc.p2Name,
		aborted = aborted or nil, reason = reason,
	})
end
function Scene.finish(key) closeScene(key, false, nil) end
function Scene.abort(key, reason) closeScene(key, true, reason) end

function Scene.startPlayers(requester, partner, animationId)
	if not isServer() then return end
	if not requester or not partner or requester == partner then return end
	if Scene.isBusy(requester) or Scene.isBusy(partner) then return end

	local p1, p2 = requester:getOnlineID(), partner:getOnlineID()
	local key = ZLCompat.sceneKey(p1, p2)
	scenes[key] = {
		p1 = p1, p2 = p2,
		p1Name = requester:getUsername(), p2Name = partner:getUsername(),
		at = getTimestampMs(), durMs = PLAYER_SCENE_TTL,
		ready = {}, finished = {}, go = false,
	}
	activePlayers[p1] = key
	activePlayers[p2] = key

	-- u10: единый origin (центр тайла инициатора) + вектор «лицом к партнёру»
	local sq, psq = requester:getSquare(), partner:getSquare()
	local fdx, fdy = 0, 1
	if sq and psq then
		local dx, dy = psq:getX() - sq:getX(), psq:getY() - sq:getY()
		if dx ~= 0 or dy ~= 0 then
			local len = math.sqrt(dx * dx + dy * dy)
			fdx, fdy = dx / len, dy / len
		end
	end
	broadcast("SceneStart", {
		kind        = "player",
		key         = key,
		p1Id        = p1,
		p1Name      = requester:getUsername(),
		p2Id        = p2,
		p2Name      = partner:getUsername(),
		animationId = animationId,
		x           = sq and sq:getX() or 0,
		y           = sq and sq:getY() or 0,
		z           = sq and sq:getZ() or 0,
		originX     = sq and (sq:getX() + 0.5) or 0,
		originY     = sq and (sq:getY() + 0.5) or 0,
		originZ     = sq and sq:getZ() or 0,
		faceDx      = fdx,
		faceDy      = fdy,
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

Events.OnTick.Add(function()
	if isServer() then sweepScenes(getTimestampMs()) end
end)

-- u10: смерть участника закрывает его сцену (broadcast погасит bump у всех)
Events.OnPlayerDeath.Add(function(p)
	if not isServer() or not p then return end
	local id = p:getOnlineID()
	for key, sc in pairs(scenes) do
		if sc.p1 == id or sc.p2 == id then Scene.abort(key, "death") end
	end
end)

return Scene
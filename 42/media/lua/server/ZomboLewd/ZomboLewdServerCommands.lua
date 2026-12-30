---@diagnostic disable: unnecessary-if
---@diagnostic disable: assign-type-mismatch
--- Server commands received from clients (module "ZomboLewd").
-- All zombie-affecting gameplay state changes must run here so they are
-- authoritative in multiplayer. The sex-scene relay and the consent-based
-- player-player flow also live here.
local ZombieHandler = require("ZomboLewd/ZomboLewdZombieHandler")
local Scene         = require("ZomboLewd/Scenes/ZomboLewdServerScene")

local ServerCommands = {}

-- u2: [targetOnlineId][requesterOnlineId] = { anim, at }
local pendingAsks = {}

-- u4: living A-Life shell check. Corpse states (CorpseOf / isDead / fake-dead /
-- grapple) are NOT living: those bodies belong to the necro paths.
local function livingAlifeShell(zombie)
	if zombie == nil or type(zombie.getModData) ~= "function" then return false end
	local ok, md = pcall(zombie.getModData, zombie)
	if not ok or type(md) ~= "table" then return false end
	if md.ProjectALifeOwned ~= true and md.ProjectALifeUID == nil then return false end
	if md.ProjectALifeCorpseOf ~= nil then return false end
	if type(zombie.isDead) == "function" then
		local okDead, dead = pcall(zombie.isDead, zombie)
		if okDead and dead == true then return false end
	end
	if type(zombie.isFakeDead) == "function" then
		local okFake, fake = pcall(zombie.isFakeDead, zombie)
		if okFake and fake == true then return false end
	end
	if type(zombie.isReanimatedForGrappleOnly) == "function" then
		local okG, grapple = pcall(zombie.isReanimatedForGrappleOnly, zombie)
		if okG and grapple == true then return false end
	end
	return true
end

-- u4: forcing a scene / tying a living A-Life shell escalates reputation
-- server-side (Reputation.onPlayerProvoked: careful -> hostile 24h, others hostile).
local function escalateProvoked(player, zombie)
	if not livingAlifeShell(zombie) then return end
	local root = _G.ProjectALife
	local reputation = type(root) == "table" and root.Reputation or nil
	if type(reputation) == "table" and type(reputation.onPlayerProvoked) == "function" then
		pcall(reputation.onPlayerProvoked, player, zombie)
	end
end

-- u6: proximity gates (same-z + Chebyshev <= 3 tiles) for every zombie-affecting
-- command. id-based commands check the server-authoritative zombie square;
-- coordinate-based commands check the client-supplied args against the requester.
local function inReach(sqA, sqB)
	if not (sqA and sqB) then return false end
	if sqA:getZ() ~= sqB:getZ() then return false end
	return math.abs(sqA:getX() - sqB:getX()) <= 3 and math.abs(sqA:getY() - sqB:getY()) <= 3
end

local function argsInRange(player, args)
	local rsq = player and player:getSquare()
	if rsq and type(args.x) == "number" and type(args.y) == "number" and type(args.z) == "number" then
		return args.z == rsq:getZ()
			and math.abs(args.x - rsq:getX()) <= 3
			and math.abs(args.y - rsq:getY()) <= 3
	end
	return true
end

ServerCommands.Subdue = function(player, args)
	if not (args and args.id) then return end
	local zombie = ZombieHandler.FindByOnlineId(args.id)
	if zombie and not zombie:isDead() then
		if not inReach(player and player:getSquare(), zombie:getSquare()) then return end
		-- u4: subdue is the forced-scene / tie path: a living A-Life shell is a
		-- provoked NPC (Reputation.onPlayerProvoked), not a stray zombie.
		-- u6: the consensual dialog flow subdues without provoking.
		if not args.consensual then escalateProvoked(player, zombie) end
		ZombieHandler.ForceSubdue(zombie)
		-- u3: the client copy never got isSubdued; rope was spent for nothing.
		sendServerCommand(ZomboLewdConfig.CommandName, "Subdue", { id = args.id })
	end
end

ServerCommands.Release = function(player, args)
	if not (args and args.id) then return end
	local zombie = ZombieHandler.FindByOnlineId(args.id)
	if zombie then
		if not inReach(player and player:getSquare(), zombie:getSquare()) then return end
		ZombieHandler.ForceRelease(zombie)
		-- u3: clients never learned the result; mirror it to every client.
		sendServerCommand(ZomboLewdConfig.CommandName, "Release", { id = args.id })
	end
end

--- Клиент после анимации просит сервер обновить метку связанного зомби
-- (сохранённый квадрат/внешность). Позицию берём серверную — она авторитетна.
ServerCommands.UpdateSubdued = function(player, args)
	if not (args and args.id) then return end
	local zombie = ZombieHandler.FindByOnlineId(args.id)
	if zombie and not zombie:isDead() then
		if not inReach(player and player:getSquare(), zombie:getSquare()) then return end
		ZombieHandler.UpdateSubdued(zombie)
	end
end

--- Lifecycle of a sex scene (zombie or player-player). The server becomes the
-- authority and mirrors the animation to everyone else.
ServerCommands.SceneStart = function(player, args)
	if not player or player:isDead() then return end
	if not (args and args.animationId) then return end

	if (args.kind or "") == "player" then
		return
	end
	-- u6: reject out-of-range coordinates and far-away targets (teleport vector).
	if not argsInRange(player, args) then return end
	local sceneZombie = ZombieHandler.FindByOnlineId(args.targetId)
	if sceneZombie ~= nil and not sceneZombie:isDead() then
		if not inReach(player:getSquare(), sceneZombie:getSquare()) then return end
		-- u4: forced scene start escalates reputation like Subdue does.
		-- u6: consensual (dialog) scenes never provoke.
		if not args.consensual then escalateProvoked(player, sceneZombie) end
	end
	Scene.startZombie(player, args)
end

--- Восстановить состояние зомби (Client → Server). Связанный (isSubdued) зомби
-- остаётся связанным — снимаются только раны/кровь/флаги смерти и анимации;
-- несвязанный сбрасывается в обычное состояние (release/fake-dead/useless).
ServerCommands.RestoreState = function(player, args)
	if not player or player:isDead() then return end
	if not (args and args.id) then return end
	local zombie = ZombieHandler.FindByOnlineId(args.id)
	if zombie == nil or zombie:isDead() then return end
	if not inReach(player:getSquare(), zombie:getSquare()) then return end

	local md = type(zombie.getModData) == "function" and zombie:getModData() or nil
	local tied = false
	if type(zombie.getVariableBoolean) == "function" then
		local ok, v = pcall(zombie.getVariableBoolean, zombie, "isSubdued")
		tied = ok and v or false
	end
	if not tied and type(md) == "table" and md.isSubdued == true then tied = true end

	local okC, CorpseRepair = pcall(require, "ZomboLewd/ZomboLewdCorpseRepair")
	local function repairDamage(z)
		if okC and CorpseRepair then
			if type(CorpseRepair.repair) == "function" then
				pcall(CorpseRepair.repair, z)
			elseif type(CorpseRepair.repairZombie) == "function" then
				pcall(CorpseRepair.repairZombie, z)
			end
		end
		if type(z.resetModelNextFrame) == "function" then pcall(z.resetModelNextFrame, z) end
	end

	if tied then
		pcall(function()
			zombie:setVariable("MustDie", false)
			zombie:setVariable("AnimInProgress", false)
		end)
		if type(zombie.setForceFakeDead) == "function" then pcall(zombie.setForceFakeDead, zombie, false) end
		if type(zombie.setFakeDead) == "function" then pcall(zombie.setFakeDead, zombie, false) end
		if type(zombie.setUseless) == "function" then pcall(zombie.setUseless, zombie, true) end
		if type(zombie.setAlwaysKnockedDown) == "function" then pcall(zombie.setAlwaysKnockedDown, zombie, true) end
		if type(zombie.setKnockedDown) == "function" then pcall(zombie.setKnockedDown, zombie, true) end
		if type(zombie.setBumpType) == "function" then pcall(zombie.setBumpType, zombie, "onback") end
		local Compat = _G.ZomboLewdProjectAlife
		if Compat and type(Compat.keepDown) == "function" then pcall(Compat.keepDown, zombie) end
		if type(ZombieHandler.ZlPutRope) == "function" then pcall(ZombieHandler.ZlPutRope, zombie) end
		pcall(function()
			zombie:getEmitter():stopAll()
			if type(zombie.getPathFindBehavior2) == "function" and zombie:getPathFindBehavior2() then
				zombie:getPathFindBehavior2():cancel()
			end
			if type(zombie.setPath2) == "function" then zombie:setPath2(nil) end
		end)
		repairDamage(zombie)
		return
	end

	ZombieHandler.ForceRelease(zombie)
	pcall(function()
		zombie:setVariable("MustDie", false)
		zombie:setVariable("AnimInProgress", false)
		zombie:setVariable("isSubdued", false)
	end)
	if type(md) == "table" then
		md.isSubdued = nil
		md.zomboLewdSubdueAt = nil
	end
	if type(zombie.setForceFakeDead) == "function" then pcall(zombie.setForceFakeDead, zombie, false) end
	if type(zombie.setFakeDead) == "function" then pcall(zombie.setFakeDead, zombie, false) end
	if type(zombie.setUseless) == "function" then pcall(zombie.setUseless, zombie, false) end
	if type(zombie.setAlwaysKnockedDown) == "function" then pcall(zombie.setAlwaysKnockedDown, zombie, false) end
	if type(zombie.knockDown) == "function" then pcall(zombie.knockDown, zombie, false) end
	pcall(function() zombie:getEmitter():stopAll() end)
	local okCloth, ClothHandler = pcall(require, "ZomboLewd/ZomboLewdClothHandler")
	if okCloth and ClothHandler and ClothHandler.DressUpZombie then
		pcall(ClothHandler.DressUpZombie, zombie)
	end
	local Compat = _G.ZomboLewdProjectAlife
	if Compat and type(Compat.release) == "function" then pcall(Compat.release, zombie) end
	repairDamage(zombie)
end

--- Восстановить труп (Client → Server): убрать повреждения с IsoDeadBody на
-- клетке, оставив его трупом (без реанимации).
ServerCommands.RestoreCorpse = function(player, args)
	if not player or player:isDead() then return end
	if not (args and args.x ~= nil and args.y ~= nil and args.z ~= nil) then return end
	if not argsInRange(player, args) then return end
	local sq = getCell():getGridSquare(args.x, args.y, args.z)
	if not sq then return end
	local okC, CorpseRepair = pcall(require, "ZomboLewd/ZomboLewdCorpseRepair")
	local function isDeadBody(o)
		return o and instanceof(o, "IsoDeadBody")
			and not (type(o.isAnimal) == "function" and o:isAnimal())
	end
	local function tryRestore(o)
		if isDeadBody(o) then
			if okC and CorpseRepair and CorpseRepair.repair then
				pcall(CorpseRepair.repair, o)
			end
			return true
		end
		return false
	end
	if tryRestore(sq:getDeadBody()) then return end
	local deadList = sq:getDeadBodys()
	if deadList then
		for i = 0, deadList:size() - 1 do
			if tryRestore(deadList:get(i)) then return end
		end
	end
	local static = sq:getStaticMovingObjects()
	if static then
		for i = 0, static:size() - 1 do
			if tryRestore(static:get(i)) then return end
		end
	end
end

ServerCommands.SceneEnd = function(player, args)
	if (args and args.kind or "") == "player" then
		-- чтобы зрители сбросили зеркальное зеркало участников
		Scene.endPlayers(args)
		return
	end
	Scene.stopZombie(args)
end

--- A player proposes sex to another player. The proposal is forwarded ONLY to
-- the target client, which may then accept or decline.
ServerCommands.AskSex = function(player, args)
	if not player or player:isDead() then return end
	if not (args and args.targetId and args.animationId) then return end

	local target = Scene.findPlayerByOnlineId(args.targetId)
	if not target or target == player then return end

	-- лёгкая проверка дистанции: предлгать можно только "рядом"
	local sqA = player:getSquare()
	local sqB = target:getSquare()
	if sqA and sqB then
		local dist = math.abs(sqA:getX() - sqB:getX()) + math.abs(sqA:getY() - sqB:getY())
		if dist > 12 then
			sendServerCommand(player, ZomboLewdConfig.CommandName, "SexDeclined", { reason = "out_of_range" })
			return
		end
	end

	local t = pendingAsks[target:getOnlineID()] or {}
	-- u3: sweep expired proposals so unanswered asks do not accumulate.
	local nowMs = getTimestampMs()
	for rid, e in pairs(t) do
		if nowMs - e.at > 30000 then t[rid] = nil end
	end
	t[player:getOnlineID()] = { anim = args.animationId, at = getTimestampMs() }
	pendingAsks[target:getOnlineID()] = t

	sendServerCommand(target, ZomboLewdConfig.CommandName, "SexAsk", {
		requesterId   = player:getOnlineID(),
		requesterName = player:getUsername(),
		animationId   = args.animationId,
		positionKey   = args.positionKey,
		x             = sqA and sqA:getX() or 0,
		y             = sqA and sqA:getY() or 0,
		z             = sqA and sqA:getZ() or 0,
	})
end

--- The target accepts: start the consensual scene on every client.
ServerCommands.AcceptSex = function(player, args)
	if not player or player:isDead() then return end
	if not (args and args.requesterId and args.animationId) then return end

	local requester = Scene.findPlayerByOnlineId(args.requesterId)
	if not requester then return end

	-- u2: AcceptSex must prove a live proposal existed (TTL = client prompt timeout).
	local t = pendingAsks[player:getOnlineID()]
	local e = t and t[requester:getOnlineID()]
	if not e or e.anim ~= args.animationId or getTimestampMs() - e.at > 30000 then return end
	t[requester:getOnlineID()] = nil

	-- u3: server-side proximity gate for player-player scenes (was client-only).
	local sqA, sqB = requester:getSquare(), player:getSquare()
	if not (sqA and sqB) then return end
	if sqA:getZ() ~= sqB:getZ() then return end
	if math.abs(sqA:getX() - sqB:getX()) > 3 or math.abs(sqA:getY() - sqB:getY()) > 3 then return end

	Scene.startPlayers(requester, player, args.animationId)
end

--- The target declines: inform the requester.
ServerCommands.DeclineSex = function(player, args)
	if not (args and args.requesterId) then return end
	local requester = Scene.findPlayerByOnlineId(args.requesterId)
	if not requester then return end
	local t = pendingAsks[player:getOnlineID()]
	if t then t[requester:getOnlineID()] = nil end
	sendServerCommand(requester, ZomboLewdConfig.CommandName, "SexDeclined", {
		requesterId = player:getOnlineID(),
		reason      = "declined",
	})
end

-- u3: the drain kill is server-authoritative in MP. Validates life, proximity,
-- and a once-per-target marker; also drops the clothing snapshot of the dead.
ServerCommands.Drain = function(player, args)
	if not player or player:isDead() then return end
	if not (args and args.id) then return end
	local zombie = ZombieHandler.FindByOnlineId(args.id)
	if not zombie or zombie:isDead() then return end
	-- u4: MP drain must never damage/kill a living A-Life shell: with
	-- serverHealthScale=0.06 (~3 HP) a single kill command drops the shell
	-- for every client. The kill belongs to A-Life, not to ZomboLewd.
	if livingAlifeShell(zombie) then return end
	local md = zombie:getModData()
	if md.zomboLewdDrained == true then return end
	local sqA, sqB = player:getSquare(), zombie:getSquare()
	if not (sqA and sqB) then return end
	if sqA:getZ() ~= sqB:getZ() then return end
	if math.abs(sqA:getX() - sqB:getX()) > 3 or math.abs(sqA:getY() - sqB:getY()) > 3 then return end
	md.zomboLewdDrained = true
	md.zomboLewdClothes = nil
	pcall(zombie.setFakeDead, zombie, true)
	pcall(zombie.Kill, zombie, player)
	pcall(zombie.setVariable, zombie, "MustDie", false)
end

-- u3: necro lease. The client reanimates its local copy for visuals; the server
-- must hold the body so its own sync/cull does not delete it mid-scene.
ServerCommands.NecroStart = function(player, args)
	if not player or player:isDead() then return end
	if not (args and args.id) then return end
	local zombie = ZombieHandler.FindByOnlineId(args.id)
	if not zombie then return end
	local sqA, sqB = player:getSquare(), zombie:getSquare()
	if not (sqA and sqB) then return end
	if sqA:getZ() ~= sqB:getZ() then return end
	if math.abs(sqA:getX() - sqB:getX()) > 3 or math.abs(sqA:getY() - sqB:getY()) > 3 then return end
	local okR, rz = pcall(zombie.reanimate, zombie)
	if okR and rz then zombie = rz end
	local md = zombie:getModData()
	md.zomboLewdNecroLease = { by = player:getOnlineID(), untilMs = getTimestampMs() + 120000 }
	pcall(zombie.setFakeDead, zombie, false)
	pcall(zombie.setUseless, zombie, true)
	pcall(zombie.setVariable, zombie, "ZomboLewdNecroScene", true)
end

ServerCommands.NecroEnd = function(player, args)
	if not (args and args.id) then return end
	local zombie = ZombieHandler.FindByOnlineId(args.id)
	if not zombie then return end
	local md = zombie:getModData()
	md.zomboLewdNecroLease = nil
	pcall(zombie.setVariable, zombie, "ZomboLewdNecroScene", false)
	pcall(zombie.setFakeDead, zombie, true)
	pcall(zombie.setUseless, zombie, true)
	pcall(zombie.setAlwaysKnockedDown, zombie, true)
	pcall(zombie.setKnockedDown, zombie, true)
end

return ServerCommands
---@diagnostic disable: unnecessary-if
---@diagnostic disable: assign-type-mismatch
--- Server commands received from clients (module "ZomboLewd").
-- All zombie-affecting gameplay state changes must run here so they are
-- authoritative in multiplayer. The sex-scene relay and the consent-based
-- player-player flow also live here.
local ZombieHandler = require("ZomboLewd/ZomboLewdZombieHandler")
local Scene         = require("ZomboLewd/Scenes/ZomboLewdServerScene")
-- u7 (problem 11): gates, escalation, the drain kill and the scene lease live
-- in the shared core (SH/ZLCore + pure predicates in SH/ZLCompat) so SP and
-- MP cannot drift. This file is TRANSPORT ONLY: it maps client commands to
-- core calls and adds the network-side effects (broadcasts, relay).
local ZLCompat = require("ZomboLewd/ZLCompat")
local ZLCore   = require("ZomboLewd/ZLCore")

local ServerCommands = {}

-- u2: [targetOnlineId][requesterOnlineId] = { anim, at }
local pendingAsks = {}

ServerCommands.Subdue = function(player, args)
	if not (args and args.id) then return end
	local zombie = ZombieHandler.FindByOnlineId(args.id)
	-- u7: dead-check, reach gate, consensual/maintain escalation split and the
	-- tie itself all run in ZLCore.subdue — the exact function SP calls.
	-- (u4 escalation: forcing a living A-Life shell is a provoked NPC; the
	--  u6 consensual dialog flow and maintenance re-binds never provoke.)
	if ZLCore.subdue(player, zombie, args.consensual, { maintain = args.maintain == true }) then
		-- u3: the client copy never got isSubdued; rope was spent for nothing.
		sendServerCommand(ZomboLewdConfig.CommandName, "Subdue", { id = args.id })
	end
end

ServerCommands.Release = function(player, args)
	if not (args and args.id) then return end
	local zombie = ZombieHandler.FindByOnlineId(args.id)
	-- u7 (problem 8): «Развязать» помечает явное развязывание игроком. Состояние
	-- «связан» читаем ДО release (ForceRelease его стирает), а верёвку изымает
	-- ТОЛЬКО сервер: на клиенте инвентарь зомби — зеркало, удаление предмета там
	-- рассинхронизировало бы и задуплило его.
	local returnRope = args.untie == true and ZombieHandler.IsTied(zombie)
	-- u7: same core as the SP untie path (reach gate + ForceRelease).
	if ZLCore.release(player, zombie) then
		if returnRope then
			ZombieHandler.TakeRopeFrom(zombie, player)
		end
		-- u3: clients never learned the result; mirror it to every client.
		sendServerCommand(ZomboLewdConfig.CommandName, "Release", { id = args.id })
	end
end

--- u8 (problem 10): раздевание/одевание цели авторитетно на сервере. Клиентский
-- прямой вызов затирался серверным зеркалом (~0.5с) — одежда «возвращалась».
ServerCommands.UndressTarget = function(player, args)
	if not (args and args.id) then return end
	local zombie = ZombieHandler.FindByOnlineId(args.id)
	if zombie == nil or zombie:isDead() then return end
	if not ZLCore.inReach(player, zombie) then return end
	local okC, CH = pcall(require, "ZomboLewd/ZomboLewdClothHandler")
	if okC and CH then CH.UndressZombie(zombie, args.option or 3) end
	sendServerCommand(ZomboLewdConfig.CommandName, "UndressTarget", { id = args.id, option = args.option or 3 })
end

ServerCommands.DressTarget = function(player, args)
	if not (args and args.id) then return end
	local zombie = ZombieHandler.FindByOnlineId(args.id)
	if zombie == nil then return end
	if not ZLCore.inReach(player, zombie) then return end
	local okC, CH = pcall(require, "ZomboLewd/ZomboLewdClothHandler")
	if okC and CH then CH.DressUpZombie(zombie) end
	sendServerCommand(ZomboLewdConfig.CommandName, "DressTarget", { id = args.id })
end

--- Клиент после анимации просит сервер обновить метку связанного зомби
-- (сохранённый квадрат/внешность). Позицию берём серверную — она авторитетна.
-- SP-эквивалент тот же самый хелпер (ZombieHandler.UpdateSubdued вызывается
-- напрямую из клиентского кода в сингле; серверной команды там и нет).
ServerCommands.UpdateSubdued = function(player, args)
	if not (args and args.id) then return end
	local zombie = ZombieHandler.FindByOnlineId(args.id)
	if zombie and not zombie:isDead() then
		if not ZLCore.inReach(player, zombie) then return end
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
	-- u6: reject out-of-range coordinates (teleport vector). u7: the predicate
	-- moved to ZLCompat.inReach; this is a transport-level check of client-
	-- supplied args, so it has no SP analogue (SP never trusts remote coords).
	local px, py, pz = ZLCore.squareCoords(player)
	if px ~= nil and type(args.x) == "number" and type(args.y) == "number" and type(args.z) == "number" then
		if not ZLCompat.inReach(args.x, args.y, args.z, px, py, pz) then return end
	end
	-- u7: the authority half (target proximity veto + escalation + modData
	-- scene lease) is the shared ZLCore.startScene — SP calls the same
	-- function from the scene runner.
	if not ZLCore.startScene(player, args) then return end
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
	if not ZLCore.inReach(player, zombie) then return end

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
	-- u7: coordinate check via the shared ZLCompat.inReach predicate (the old
	-- local argsInRange is gone). Missing coords stay allowed as before.
	local rx, ry, rz = ZLCore.squareCoords(player)
	if rx ~= nil and type(args.x) == "number" and type(args.y) == "number" and type(args.z) == "number" then
		if not ZLCompat.inReach(args.x, args.y, args.z, rx, ry, rz) then return end
	end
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
		local sc = args and args.key and Scene.get(args.key)
		if not sc then return end                      -- уже закрыта → повтор игнорируется
		local id = player:getOnlineID()
		if id ~= sc.p1 and id ~= sc.p2 then return end -- только участник, строго по id
		if args.aborted then
			Scene.abort(args.key, "aborted")           -- отмена гасит обоих сразу
		else
			sc.finished[id] = true
			if sc.finished[sc.p1] and sc.finished[sc.p2] then
				Scene.finish(args.key)                 -- естественный конец — после ОБЕИХ половин
			end
		end
		return
	end
	Scene.stopZombie(args)
end

-- u10: барьер старта. Оба готовы + финальная проверка дистанции → SceneGo.
ServerCommands.SceneReady = function(player, args)
	if not player or player:isDead() then return end
	local sc = args and args.key and Scene.get(args.key)
	if not sc then return end
	local id = player:getOnlineID()
	if id ~= sc.p1 and id ~= sc.p2 then return end
	local a = Scene.findPlayerByOnlineId(sc.p1)
	local b = Scene.findPlayerByOnlineId(sc.p2)
	if not a or not b or a:isDead() or b:isDead() or not ZLCore.inReach(a, b) then
		Scene.abort(args.key, "out_of_range")
		return
	end
	sc.ready[id] = true
	if sc.ready[sc.p1] and sc.ready[sc.p2] then
		sc.go = true
		sendServerCommand(ZomboLewdConfig.CommandName, "SceneGo", { key = args.key })
	end
end

--- A player proposes sex to another player. The proposal is forwarded ONLY to
-- the target client, which may then accept or decline.
ServerCommands.AskSex = function(player, args)
	if not player or player:isDead() then return end
	if not (args and args.targetId and args.animationId) then return end

	local target = Scene.findPlayerByOnlineId(args.targetId)
	if not target or target == player then return end

	-- u9: ask/accept/client all use the same ZLCore.inReach predicate.
	local sqA = player:getSquare()
	if not ZLCore.inReach(player, target) then
		sendServerCommand(player, ZomboLewdConfig.CommandName, "SexDeclined", { requesterId = player:getOnlineID(), reason = "out_of_range" })
		return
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
	if not e or e.anim ~= args.animationId or getTimestampMs() - e.at > 30000 then
		sendServerCommand(player, ZomboLewdConfig.CommandName, "SexDeclined", { requesterId = requester:getOnlineID(), reason = "expired" })
		sendServerCommand(requester, ZomboLewdConfig.CommandName, "SexDeclined", { requesterId = requester:getOnlineID(), reason = "expired" })
		return
	end
	t[requester:getOnlineID()] = nil

	-- u3: server-side proximity gate for player-player scenes (was client-only).
	-- u7: same-z + Chebyshev<=3 predicate now defined in ZLCompat.inReach.
	if not ZLCore.inReach(requester, player) then
		sendServerCommand(player, ZomboLewdConfig.CommandName, "SexDeclined", { requesterId = requester:getOnlineID(), reason = "out_of_range" })
		sendServerCommand(requester, ZomboLewdConfig.CommandName, "SexDeclined", { requesterId = requester:getOnlineID(), reason = "out_of_range" })
		return
	end

	-- u9: a player already inside a scene cannot start another one.
	if Scene.isBusy(requester) or Scene.isBusy(player) then
		sendServerCommand(player, ZomboLewdConfig.CommandName, "SexDeclined", { requesterId = requester:getOnlineID(), reason = "busy" })
		sendServerCommand(requester, ZomboLewdConfig.CommandName, "SexDeclined", { requesterId = requester:getOnlineID(), reason = "busy" })
		return
	end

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
-- u7: all of that moved into ZLCore.drain (shared with the SP completion path
-- in ApplyBasicTraits). The once-per-target marker is modData (zomboLewdDrained),
-- never a client-side table, so the dedicated server reads the same truth.
ServerCommands.Drain = function(player, args)
	if not player or player:isDead() then return end
	if not (args and args.id) then return end
	-- u4: MP drain must never damage/kill a living A-Life shell: with
	-- serverHealthScale=0.06 (~3 HP) a single kill command drops the shell
	-- for every client. The kill belongs to A-Life, not to ZomboLewd.
	-- This refusal is MP-transport-specific (other clients hold a copy);
	-- the SP caller omits refuseLivingShell — see ZLCore.drain's comment.
	ZLCore.drain(player, ZombieHandler.FindByOnlineId(args.id),
		{ refuseLivingShell = true })
end

-- u3: necro lease. The client reanimates its local copy for visuals; the server
-- must hold the body so its own sync/cull does not delete it mid-scene.
ServerCommands.NecroStart = function(player, args)
	if not player or player:isDead() then return end
	if not (args and args.id) then return end
	local zombie = ZombieHandler.FindByOnlineId(args.id)
	if not zombie then return end
	-- u7: same-z + Chebyshev<=3 proximity gate via the shared predicate.
	if not ZLCore.inReach(player, zombie) then return end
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

-- u10: смерть сметает предложения умершего (и входящие, и исходящие)
Events.OnPlayerDeath.Add(function(p)
	if not isServer() or not p then return end
	local id = p:getOnlineID()
	pendingAsks[id] = nil
	for _, t in pairs(pendingAsks) do t[id] = nil end
end)

return ServerCommands
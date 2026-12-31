--- Commands received by the client from the server (module "ZomboLewd").
-- They mirror idempotent zombie state changes, relay the sex scenes for other
-- players to see, and carry the consent proposals for player-player sex.
local ZombieHandler  = require("ZomboLewd/ZomboLewdZombieHandler")
local ZLMultiplayer  = require("ZomboLewd/ZLMultiplayer")

local ClientCommands = {}
-- u3: these were bare globals; nothing in the mod assigns them. Bind locally.
local ZombieHandler = require("ZomboLewd/ZomboLewdZombieHandler")
local ZLMultiplayer = require("ZomboLewd/ZLMultiplayer")

ClientCommands.Subdue = function(args)
	if not (args and args.id) then return end
	local zombie = ZombieHandler.FindByOnlineId(args.id)
	if zombie then
		ZombieHandler.ForceSubdue(zombie)
	end
end

ClientCommands.Release = function(args)
	if not (args and args.id) then return end
	local zombie = ZombieHandler.FindByOnlineId(args.id)
	if zombie then
		ZombieHandler.ForceRelease(zombie)
	end
end

--- u8 (problem 10): зеркала серверного раздевания/одевания цели. На клиенте
-- UndressZombie guarded isClient() — меняется только визуал, не инвентарь.
ClientCommands.UndressTarget = function(args)
	if not (args and args.id) then return end
	local z = ZombieHandler.FindByOnlineId(args.id)
	if z then
		local okC, CH = pcall(require, "ZomboLewd/ZomboLewdClothHandler")
		if okC and CH then CH.UndressZombie(z, args.option or 3) end
	end
end

ClientCommands.DressTarget = function(args)
	if not (args and args.id) then return end
	local z = ZombieHandler.FindByOnlineId(args.id)
	if z then
		local okC, CH = pcall(require, "ZomboLewd/ZomboLewdClothHandler")
		if okC and CH then CH.DressUpZombie(z) end
	end
end

ClientCommands.SceneStart = function(args)
	ZLMultiplayer.onSceneStart(args)
end

--- Сервер просит этого клиента начать сцену с зомби/NPC (например, из диалога
-- Project A-Life). Клиент сам крутит свою половину и уведомляет сервер.
ClientCommands.StartSceneWith = function(args)
	if not (args and args.id) then return end
	local zombie = ZombieHandler.FindByOnlineId(args.id)
	if not zombie or zombie:isDead() then return end
	local Compat = _G.ZomboLewdProjectAlife
	if Compat and type(Compat.startLocalScene) == "function" then
		-- u6: the dialog flow is consensual: no reputation escalation.
		Compat.startLocalScene(getPlayer(), zombie, true)
	end
end

ClientCommands.SceneEnd = function(args)
	ZLMultiplayer.onSceneEnd(args)
end

ClientCommands.SceneGo = function(args)
	if args and args.key then ZLMultiplayer.releaseGo(args.key) end
end

ClientCommands.SexAsk = function(args)
	ZLMultiplayer.showSexAsk(args)
end

ClientCommands.SexDeclined = function(args)
	ZLMultiplayer.onSexDeclined(args)
end

return ClientCommands
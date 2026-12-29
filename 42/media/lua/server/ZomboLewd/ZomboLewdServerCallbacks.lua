---@diagnostic disable: unnecessary-if
---@diagnostic disable: param-type-mismatch

local Callbacks = {}

local ServerCommands = {}
local IgnoredCommands = {}

local CommandName = ZomboLewdConfig.CommandName

--- Internal function for listening to server commands
-- @param module string, should be default "ZomboLewd"
-- @param command string should be the name as the command in ZomboLewdServerCommands
-- @param IsoPlayer player that sent the command
local function onClientCommand(module, command, player, args)
	if not isServer() or module ~= CommandName then return end

	-- ленивая загрузка обработчиков команд от клиентов
	if not Callbacks.ServerCommands then
		Callbacks.ServerCommands = require("ZomboLewd/ZomboLewdServerCommands")
	end
	local commands = Callbacks.ServerCommands

	if commands[command] then
		commands[command](player, args)
	elseif not IgnoredCommands[command] then
		IgnoredCommands[command] = true
		if DebugLog and DebugLog.log then
			DebugLog.log(string.format("[Zombolewd] Ignoring unknown client command '%s'", command))
		end
	end
end

--- Sends server commands to all the clients
-- @param command string should be the name of the command located in the client's ZomboLewdCommands
function Callbacks:sendServerCommand(command, ...)
	if not isServer() then return end

	sendServerCommand(CommandName, command, {...})
end

--- Hook up event listeners
Events.OnClientCommand.Add(onClientCommand)

return Callbacks
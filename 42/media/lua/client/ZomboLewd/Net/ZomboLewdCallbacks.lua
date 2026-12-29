---@diagnostic disable: param-type-mismatch

local Callbacks = {}

local ClientCommands = {}
local IgnoredCommands = {}

local CommandName = ZomboLewdConfig.CommandName

--- Internal function for listening to server commands
-- @param module string, should be default "ZomboLewd"
-- @param command string should be the name as the command in ZomboLewdClientCommands
local function onServerCommand(module, command, args)
	if not isClient() or module ~= CommandName then return end

	-- ленивая загрузка обработчиков команд от сервера
	if not Callbacks.ClientCommands then
		Callbacks.ClientCommands = require("ZomboLewd/Net/ZomboLewdClientCommands")
	end
	local commands = Callbacks.ClientCommands

	if commands[command] then
		commands[command](args)
	elseif not IgnoredCommands[command] then
		IgnoredCommands[command] = true
		DebugLog.log(string.format("[Zombolewd] Ignoring unknown server command '%s'", command))
	end
end

--- Sends client commands to the server
-- @param command string should be the name of the command located in ZomboLewdServerCommands
function Callbacks:sendClientCommand(command, ...)
	if not isClient() then return end

	sendClientCommand(getPlayer(), CommandName, command, {...})
end

--- Hook up event listeners
Events.OnServerCommand.Add(onServerCommand)

return Callbacks
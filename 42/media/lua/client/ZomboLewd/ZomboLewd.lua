---@diagnostic disable: inject-field
--- Activates the client and their modules

local Client = {
	AnimationUtils = require("ZomboLewd/Animation/ZomboLewdAnimationUtils"),
	Callbacks = require("ZomboLewd/Net/ZomboLewdCallbacks"),
	ContextMenu = require("ZomboLewd/ContextMenu/ZomboLewdContextMenu"),
	AnimationHandler = require("ZomboLewd/Animation/ZomboLewdAnimationHandler"),
	ClothHandler = require("ZomboLewd/ZomboLewdClothHandler"),
	ZombieHandler = require("ZomboLewd/ZomboLewdZombieHandler"),
	SexPlay = require("ZomboLewd/ZLSexPlay"),
	KeyHandler = require("ZomboLewd/Input/ZomboLewdKeyHandler"),
	Multiplayer = require("ZomboLewd/ZLMultiplayer"),
}

local function Init()
	--- Injects the Client data to all modules so they too can access the other modules without going through global
	for name, module in pairs(Client) do
		module.Client = Client
	end
end

Init()

--- Helper function to determine if this is a solo or multiplayer game
function Client:IsMultiplayer()
	return getWorld():getGameMode() == "Multiplayer"
end

return Client
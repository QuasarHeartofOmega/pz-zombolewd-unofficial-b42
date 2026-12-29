--- Activates the server and their modules

local Server = {
	Callbacks = require("ZomboLewd/ZomboLewdServerCallbacks"),
}

--- Injects the server into all the modules so they too can access server-sided modules without going through global
for _, module in pairs(Server) do
	module.Server = Server
end

return Server
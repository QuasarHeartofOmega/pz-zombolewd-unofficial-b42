-- u3: feed gate, scene-tight realign, patch marker, transport static guards.
local H = dofile("tests/harness.lua")
local C = H.ZLCompat

H.check(C.PATCH == H.PATCH, "u3 marker matches PATCH_VERSION.txt")

H.check(C.mayFeed(false, false, false, false) == true, "living fresh target feeds")
H.check(C.mayFeed(true, false, false, false) == false, "dead target never feeds")
H.check(C.mayFeed(false, true, false, false) == false, "fake-dead never feeds")
H.check(C.mayFeed(false, false, true, false) == false, "drained target feeds once")
H.check(C.mayFeed(false, false, false, true) == false, "necro scene never feeds")

H.check(C.realignMode(10, 10, 10.1, 10) == "none", "default deadzone keeps u1 behavior")
H.check(C.realignMode(10, 10, 10.1, 10, 0.05, 0.35) == "glide", "scene deadzone corrects 0.1 drift")
H.check(C.realignMode(10, 10, 10.4, 10, 0.05, 0.35) == "snap", "scene snap threshold honored")

local function readAll(path)
    local f = assert(io.open(path, "r"))
    local s = f:read("*a")
    f:close()
    return s
end

local cc = readAll("42/media/lua/client/ZomboLewd/Net/ZomboLewdClientCommands.lua")
H.check(cc:find("local ZombieHandler = require", 1, true) ~= nil, "client commands bind ZombieHandler locally")
H.check(cc:find("local ZLMultiplayer = require", 1, true) ~= nil, "client commands bind ZLMultiplayer locally")

local sc = readAll("42/media/lua/server/ZomboLewd/ZomboLewdServerCommands.lua")
H.check(sc:find('sendServerCommand(ZomboLewdConfig.CommandName, "Subdue"', 1, true) ~= nil,
    "Subdue result is broadcast to clients")
H.check(sc:find('sendServerCommand(ZomboLewdConfig.CommandName, "Release"', 1, true) ~= nil,
    "Release result is broadcast to clients")
H.check(sc:find("ServerCommands.Drain", 1, true) ~= nil, "server-authoritative Drain exists")
H.finish()

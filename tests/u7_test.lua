-- u7 part 1 (problems 1-3): u4 talk-row regression, u3 scene jitter, u4 menu
-- pick. String guards over the patched files + pure pickNear checks, harness
-- pattern from tests/u3_test.lua. Busy-latch (part 3) and problem-11
-- predicates (part 2) are NOT covered here.
local H = dofile("tests/harness.lua")
local C = H.ZLCompat

local function readAll(path)
    local f = assert(io.open(path, "r"))
    local s = f:read("*a")
    f:close()
    return s
end

-- Problem 1: the intent row is (re)added unconditionally with a live show
-- predicate; the u4 "skip addChoice when hookRegistered" guard is gone; a
-- missing API queues a one-shot OnTick retry instead of returning forever.
local pa = readAll("42/media/lua/client/ZomboLewd/Mods/ProjectAlife.lua")
H.check(pa:find("if not hookRegistered then", 1, true) == nil, "1: no hookRegistered skip guard")
H.check(pa:find("show  = showForOppositeSex", 1, true) ~= nil, "1: addChoice keeps live show")
H.check(pa:find("Events.OnTick.Add(retryRegisterTalkIntent)", 1, true) ~= nil, "1: missing API queues OnTick retry")
H.check(pa:find("Events.OnTick.Remove(retryRegisterTalkIntent)", 1, true) ~= nil, "1: retry removed after success")

-- Problem 2a: default offset spreads actors along the facing (0.4 tiles),
-- symmetric around the origin; the collapsing {0,0} default is gone.
local ah = readAll("42/media/lua/client/ZomboLewd/Animation/ZomboLewdAnimationHandler.lua")
H.check(ah:find("local DEFAULT_SPREAD = 0.4", 1, true) ~= nil, "2a: default spread 0.4 tiles")
H.check(ah:find("(idx - (#actors + 1) / 2) * DEFAULT_SPREAD", 1, true) ~= nil, "2a: symmetric per-actor spread")
H.check(ah:find("local offset = assignedPos.offset", 1, true) ~= nil, "2a: config offset honored")
H.check(ah:find("assignedPos.offset or { x = 0, y = 0 }", 1, true) == nil, "2a: collapsing default removed")
-- Problem 2b/2d: scene deadzone widened to 0.2; origin is the tile center.
H.check(ah:find("holdPos.x, holdPos.y, 0.2, 0.35", 1, true) ~= nil, "2b: scene deadzone 0.2")
H.check(ah:find("originSquare:getX() + 0.5, originSquare:getY() + 0.5", 1, true) ~= nil, "2d: origin at tile center")

-- Problem 3: the clicked square is the primary target source; pickNear is
-- only the crowd/near-miss fallback with a 1.5 tile radius (was 0.5).
local cm = readAll("42/media/lua/client/ZomboLewd/ContextMenu/ZomboLewdContextMenu.lua")
H.check(cm:find("zombiesOnSquare(squares[1])", 1, true) ~= nil, "3: primary source = clicked square")
H.check(cm:find("ZLCompat.pickNear(zombieCandidates, clickX, clickY, 1.5)", 1, true) ~= nil, "3: fallback radius 1.5")
H.check(cm:find("pickNear(zombieCandidates, clickX, clickY, 0.5)", 1, true) == nil, "3: old 0.5 gate removed")

-- pickNear stays pure and deterministic: distance first, numeric id tie-break.
local cands = {
    { x = 10.0, y = 10.0, id = 7 },
    { x = 10.0, y = 10.0, id = 3 },
    { x = 11.2, y = 10.0, id = 1 },
}
H.check(C.pickNear(cands, 10, 10, 1.5).id == 3, "3: tie-break on lowest id")
H.check(C.pickNear(cands, 10, 10, 0.5).id == 3, "3: near pick unchanged")
H.check(C.pickNear({ { x = 11.2, y = 10.0, id = 1 } }, 10, 10, 0.5) == nil, "3: 0.5 misses prone-body reach")
H.check(C.pickNear({ { x = 11.2, y = 10.0, id = 1 } }, 10, 10, 1.5).id == 1, "3: 1.5 covers prone-body reach")
H.finish()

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

--------------------------------------------------------------------------------
-- Part 2 (problem 11): the shared gates live ONLY in ZLCompat. Pure checks of
-- the predicates ZLCore applies in SP, on the MP server and on MP clients.
--------------------------------------------------------------------------------

-- inReach: same-z Chebyshev command gate (u6's server-local inReach semantics).
H.check(C.inReach(10, 10, 0, 12, 12, 0) == true, "11: inReach diagonal corner ok")
H.check(C.inReach(10, 10, 0, 13, 13, 0, 3) == true, "11: corner exactly at limit allowed (u6 both-axis <=3)")
H.check(C.inReach(10, 10, 0, 14, 12, 0) == false, "11: inReach Chebyshev>3 refused")
H.check(C.inReach(0, 0, 0, 5, 0, 0, 6) == true, "11: custom radius honored")
H.check(C.inReach(0, 0, 0, 5, 0, 0) == false, "11: default radius is COMMAND_REACH")
H.check(C.inReach(10, 10, 1, 10, 10, 0) == false, "11: inReach cross-z refused")
H.check(C.inReach(10, 10, nil, 10, 10, 0) == false, "11: inReach nil coord fails closed")
H.check(C.inReach(0 / 0, 1, 0, 1, 1, 0) == false, "11: inReach NaN fails closed")
H.check(C.COMMAND_REACH == 3, "11: command reach constant is 3")

-- inReachSum: the AskSex proposal gate (Manhattan, z-agnostic) — semantics
-- carried one-to-one from the old inline server code.
H.check(C.inReachSum(0, 0, 6, 6, 12) == true, "11: ask 12-sum allowed")
H.check(C.inReachSum(0, 0, 6, 7, 12) == false, "11: ask 13-sum refused")
H.check(C.inReachSum(0, 0, 0, 100) == false, "11: ask far refused")

-- mayEscalate: forced + living shell only; consensual never escalates.
H.check(C.mayEscalate(nil, true) == true, "11: forced shell escalates")
H.check(C.mayEscalate(false, true) == true, "11: explicit forced escalates")
H.check(C.mayEscalate(true, true) == false, "11: consensual never escalates")
H.check(C.mayEscalate(nil, false) == false, "11: non-shell never escalates")
H.check(C.mayEscalate(nil, nil) == false, "11: unknown shell does not escalate")

-- isLivingShell / isDeadShell: ONE implementation of both A-Life body truth.
local owned = { ProjectALifeOwned = true }
local uidmd = { ProjectALifeUID = "u1" }
H.check(C.isLivingShell(owned, {}) == true, "11: owned + no flags is a living shell")
H.check(C.isLivingShell(uidmd, {}) == true, "11: uid-only body counts (old server rule)")
H.check(C.isLivingShell({}, {}) == false, "11: plain zombie is no shell")
H.check(C.isLivingShell(nil, {}) == false, "11: nil modData is no shell")
H.check(C.isLivingShell(owned, { dead = true }) == false, "11: dead owner is no living shell")
H.check(C.isLivingShell(owned, { fakeDead = true }) == false, "11: fake-dead owner is no living shell")
H.check(C.isLivingShell(owned, { grappleOnly = true }) == false, "11: grapple reanimation is not living")
H.check(C.isLivingShell({ ProjectALifeOwned = true, ProjectALifeCorpseOf = "x" }, {}) == false,
    "11: CorpseOf marker kills shell")
H.check(C.isLivingShell(owned, { speechAlive = false }) == false, "11: Speech.alive=false de-lives the shell")
H.check(C.isLivingShell(owned, { speechAlive = nil }) == true, "11: missing Speech is unknown, not dead")
H.check(C.isDeadShell(owned, { dead = true }) == true, "11: dead owner is a corpse shell")
H.check(C.isDeadShell(uidmd, { fakeDead = true }) == true, "11: fake-dead uid body is a corpse shell")
H.check(C.isDeadShell(uidmd, { grappleOnly = true }) == true, "11: grapple body is a corpse shell")
H.check(C.isDeadShell({ ProjectALifeCorpseOf = "x" }, {}) == true, "11: CorpseOf alone counts (old isCorpse gate)")
H.check(C.isDeadShell(owned, { speechAlive = false }) == true, "11: Speech.alive=false corpse (old client-only check shared)")
H.check(C.isDeadShell({}, { dead = true }) == false, "11: plain zombie never an A-Life corpse shell")
H.check(C.isDeadShell(owned, { dead = false, fakeDead = false, speechAlive = true }) == false,
    "11: living marks are not a corpse shell")
H.check(C.isLivingShell(owned, { dead = false, fakeDead = false, speechAlive = true }) == true,
    "11: living and dead shell predicates are consistent on the same flags")

-- ModData-backed markers (dedicated-safe, requirement C).
H.check(C.sceneLeaseHeld({ zomboLewdSceneLease = true }) == true, "11: lease read from modData")
H.check(C.sceneLeaseHeld({ zomboLewdSceneLease = "yes" }) == false, "11: lease is a strict boolean")
H.check(C.sceneLeaseHeld(nil) == false, "11: nil modData holds no lease")
H.check(C.drainSpent({ zomboLewdDrained = true }) == true, "11: drain once-marker read from modData")
H.check(C.drainSpent({}) == false, "11: fresh target not yet drained")

-- mayFeed keeps guarding the SP feed path with the same drained marker.
H.check(C.mayFeed(false, false, C.drainSpent({ zomboLewdDrained = true }), false) == false,
    "11: feed refuses once-marker target (shared predicate)")

H.finish()

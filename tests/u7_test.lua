-- u7 tests. String guards over the patched files + pure ZLCompat checks, harness
-- pattern from tests/u3_test.lua. Coverage:
--   part 1 (problems 1-3): talk row, scene jitter/offset, target pick;
--   part 2 (problem 11): the shared SP/MP gates as pure predicates;
--   part 3 (problems 5-9): busy latch, side effects after the reach gate,
--          corpse appearance snapshot, untie + rope return, rope ModOption.
-- Structural guards prove the code SHAPE (ordering, one owner, one writer);
-- they do not prove in-game behaviour - that needs the RELEASING.md smoke.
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

-- Problem 2a (u8): spread reverted to 0 — the anim assets already encode the
-- pair's relative pose; the symmetric formula stays (config offsets honored).
local ah = readAll("42/media/lua/client/ZomboLewd/Animation/ZomboLewdAnimationHandler.lua")
H.check(ah:find("local DEFAULT_SPREAD = 0", 1, true) ~= nil, "2a: default spread 0 tiles (u8)")
H.check(ah:find("(idx - (#actors + 1) / 2) * DEFAULT_SPREAD", 1, true) ~= nil, "2a: symmetric per-actor spread")
H.check(ah:find("local offset = assignedPos.offset", 1, true) ~= nil, "2a: config offset honored")
H.check(ah:find("assignedPos.offset or { x = 0, y = 0 }", 1, true) == nil, "2a: collapsing default removed")
-- Problem 2b/2d (u8): deadzone back to 0.05; origin is the tile center.
H.check(ah:find("holdPos.x, holdPos.y, 0.05, 0.35", 1, true) ~= nil, "2b: scene deadzone 0.05 (u8)")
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
H.check(C.isDeadShell(owned, { speechAlive = false }) == true, "11: Speech.alive=false corpse (shared now)")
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

--------------------------------------------------------------------------------
-- Part 3 (problems 5-9): scene lifecycle ordering, corpse appearance, untie.
--------------------------------------------------------------------------------

local sp = readAll("42/media/lua/client/ZomboLewd/ZLSexPlay.lua")
local zh = readAll("42/media/lua/shared/ZomboLewd/ZomboLewdZombieHandler.lua")

-- 7b: the busy latch is SYNCHRONOUS. Taken on entry to the scene runner, i.e.
-- before the animation is queued, so isBusy() is true during the approach and
-- waitToStart phase and a second E press cannot break the first scene.
local latchAt = sp:find("if not latchScene(player, scene) then return false end", 1, true)
local playAt = latchAt and sp:find("AnimationHandler.Play(", latchAt, true)
H.check(latchAt ~= nil and playAt ~= nil and latchAt < playAt,
    "7b: busy latch taken before the animation is queued")
-- One writer for the busy table: the assignment exists only inside latchScene.
local writes = select(2, sp:gsub("activeSexScenes%[player%] = scene", ""))
H.check(writes == 1, "7b: single writer of the busy table (latchScene only)")
H.check(sp:find("unlatchScene(ply, scene)", 1, true) ~= nil,
    "7b: the scene teardown releases the latch through the owner-aware helper")
H.check(sp:find("elseif scene and not scene.started then", 1, true) ~= nil,
    "7b: abort() drops a latched-but-never-started scene")

-- 7a + 6: every target side effect lives in setupTarget() and that function is
-- called from Start — i.e. after Play passed its reach gate, never on entry.
local startAt = sp:find("scene.started = true", 1, true)
local stopAt = startAt and sp:find("Stop = function", startAt, true)
local setupCall = startAt and sp:find("setupTarget()", startAt, true)
local setupDef = sp:find("local function setupTarget()", 1, true)
local knockDown = setupDef and sp:find("targetZombie:setAlwaysKnockedDown(false)", setupDef, true)
local holdAt = setupDef and sp:find("Compat.hold", setupDef, true)
H.check(startAt ~= nil and setupCall ~= nil and stopAt ~= nil and setupCall < stopAt,
    "6: the target setup is called inside the Start callback")
H.check(setupDef ~= nil and holdAt ~= nil and holdAt > setupDef,
    "6: the A-Life lease is taken inside setupTarget, not on entry")
H.check(setupDef ~= nil and knockDown ~= nil and knockDown > setupDef,
    "7a: knocked-down clear moved to Start (same tick as the partner bump)")
H.check(sp:find("if not scene.started then", 1, true) ~= nil,
    "6: a refused scene must not unwind tie/dress state it never applied")
H.check(sp:find("if scene.necroLease then", 1, true) ~= nil,
    "6: NecroEnd is only sent when NecroStart was actually requested")

-- 5a: the appearance snapshot is captured BEFORE reanimate() and applied AFTER.
local captureAt = sp:find("appearanceSnap = ZombieHandler.CaptureAppearance(zombie)", 1, true)
local reanimAt = sp:find("pcall(zombie.reanimate, zombie)", 1, true)
local restoreAt = sp:find("RestoreAppearance, zombie, appearanceSnap", 1, true)
H.check(captureAt ~= nil and reanimAt ~= nil and captureAt < reanimAt,
    "5a: corpse appearance snapshot taken before reanimate()")
H.check(restoreAt ~= nil and reanimAt ~= nil and restoreAt > reanimAt,
    "5a: snapshot re-applied to the reanimated body")
-- The snapshot travels with the scene and is re-applied before the body is
-- turned back into a corpse, so the look survives the whole scene.
local cleanupRestore = sp:find("RestoreAppearance, zomb, appearanceSnap", 1, true)
local killAt = sp:find("zomb:Kill(ply)", 1, true)
H.check(cleanupRestore ~= nil and killAt ~= nil and cleanupRestore < killAt,
    "5: appearance restored before the body becomes a corpse again")
H.check(sp:find("consensual, appearanceSnap)", 1, true) ~= nil,
    "5: the snapshot is handed to the scene runner (not lost)")
-- 5b: Cbox_ZUndress now also runs for necro targets (living path unchanged).
local undressCalls = select(2, sp:gsub("ClothHandler%.UndressZombie%(targetZombie, zOpt%)", ""))
H.check(undressCalls == 2, "5b: necro scenes honor Cbox_ZUndress like living ones")

-- 8: untie exists in the UI and returns the rope through the authority only.
local rz = readAll("42/media/lua/client/ZomboLewd/ContextMenu/ZLRapeZombie.lua")
H.check(rz:find('getText("ContextMenu_Untie")', 1, true) ~= nil, "8: untie menu row exists")
H.check(rz:find("ZombieHandler.Release(zombie, { untie = true })", 1, true) ~= nil,
    "8: untie runs the shared release path (ZLCore), not a local copy")
local ropeCalls = select(2, zh:gsub("ZombieHandler%.TakeRopeFrom", ""))
H.check(ropeCalls == 2, "8: rope return implemented and called once in the handler")
local sc = readAll("42/media/lua/server/ZomboLewd/ZomboLewdServerCommands.lua")
H.check(sc:find("ZombieHandler.TakeRopeFrom(zombie, player)", 1, true) ~= nil,
    "8: multiplayer rope return happens on the server (no client dupe)")
H.check(sc:find("ZLCore.release(player, zombie)", 1, true) ~= nil,
    "8: server release still runs the shared core")

-- 9 (u8): the rope ModOption is registered default-ON and gates only a NEW tie.
local mo = readAll("42/media/lua/client/ModOptionsZomboLewd.lua")
H.check(mo:find('addTickBox("box_RequireRopeForScene", getText("IGUI_RequireRopeForScene"), true',
    1, true) ~= nil, "9: option registered with default on (u8)")
H.check(sp:find("function ZLSexPlay.sceneRopeMissing(player, zombie)", 1, true) ~= nil,
    "9: rope requirement read through the single nil-safe option reader")
H.check(sp:find('if zombie:getVariableBoolean("isSubdued") then return false end', 1, true) ~= nil,
    "9: already-tied targets are not gated")
local kh = readAll("42/media/lua/client/ZomboLewd/Input/ZomboLewdKeyHandler.lua")
H.check(kh:find("if refuseNeedRope() then return end", 1, true) ~= nil,
    "9: the E path refuses visibly when the option is on and no rope is carried")

-- UI labels for the new rows/options exist in BOTH shipped translations
-- (a missing key shows the raw key in the menu).
for _, lang in ipairs({ "EN", "RU" }) do
    local ctxJson = readAll("42/media/lua/shared/Translate/" .. lang .. "/ContextMenu.json")
    local iguiJson = readAll("42/media/lua/shared/Translate/" .. lang .. "/IG_UI.json")
    H.check(ctxJson:find('"ContextMenu_Untie"', 1, true) ~= nil, lang .. ": untie label exists")
    H.check(iguiJson:find('"IGUI_RequireRopeForScene"', 1, true) ~= nil, lang .. ": option label exists")
    H.check(iguiJson:find('"IGUI_Phrase_need_rope"', 1, true) ~= nil, lang .. ": refusal phrase exists")
end

H.finish()

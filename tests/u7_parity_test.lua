-- u7 part 2 (problem 11): SP/MP authority PARITY, statically.
-- Harness pattern from tests/u3_test.lua: read the actual shipped files and
-- assert the structural rules. What this proves:
--   1) every zombie-affecting public ServerCommands path in the u7 four-path
--      scope (Subdue/Release/UpdateSubdued/SceneStart/SceneEnd/Drain) is
--      implemented by shared code that SP can also reach;
--   2) no gate (reach / consensual / living-shell / once-per-target / lease)
--      is DEFINED in server/ — the definitions live in SH/ZLCompat (pure) and
--      are applied by SH/ZLCore;
--   3) markers the dedicated server needs are modData fields written through
--      the core, never client-only globals;
--   4) no duplicated, non-equivalent implementation of the same predicate
--      (living/dead shell, drained, lease) survives.
-- This is a STATIC parity check. Live multiplayer was NOT verified — the
-- wording for the changelog is "parity enforced statically, live MP untested".
local H = dofile("tests/harness.lua")

local function readAll(path)
    local f = assert(io.open(path, "r"))
    local s = f:read("*a")
    f:close()
    return s
end

local compat = readAll("42/media/lua/shared/ZomboLewd/ZLCompat.lua")
local core   = readAll("42/media/lua/shared/ZomboLewd/ZLCore.lua")
local zh     = readAll("42/media/lua/shared/ZomboLewd/ZomboLewdZombieHandler.lua")
local sc     = readAll("42/media/lua/server/ZomboLewd/ZomboLewdServerCommands.lua")
local sp     = readAll("42/media/lua/client/ZomboLewd/ZLSexPlay.lua")
local ab     = readAll("42/media/lua/client/ZomboLewd/Animation/Effects/ApplyBasicTraits.lua")
local pa     = readAll("42/media/lua/client/ZomboLewd/Mods/ProjectAlife.lua")
local tie    = readAll("42/media/lua/server/ZomboLewd/Mods/ZomboLewdProjectAlifeTie.lua")
local pers   = readAll("42/media/lua/server/ZomboLewd/ZomboLewdSubduedPersistence.lua")

-- (1) shared core is the single implementation, reachable from every transport.
H.check(sc:find('require("ZomboLewd/ZLCore")', 1, true) ~= nil,
    "1: MP server commands run the shared core")
H.check(sc:find("ZLCore.subdue(player, zombie, args.consensual", 1, true) ~= nil,
    "1: ServerCommands.Subdue delegates to ZLCore.subdue")
H.check(sc:find("ZLCore.release(player, zombie)", 1, true) ~= nil,
    "1: ServerCommands.Release delegates to ZLCore.release")
H.check(sc:find("ZLCore.startScene(player, args)", 1, true) ~= nil,
    "1: ServerCommands.SceneStart delegates to ZLCore.startScene")
H.check(sc:find("ZLCore.drain(player,", 1, true) ~= nil,
    "1: ServerCommands.Drain delegates to ZLCore.drain")
H.check(sc:find("ZombieHandler.UpdateSubdued(zombie)", 1, true) ~= nil,
    "1: ServerCommands.UpdateSubdued uses the shared handler helper")
-- SP equivalents: the client/SP paths call the same core functions.
H.check(zh:find("core.subdue(getPlayer(), zombie, consensual", 1, true) ~= nil,
    "1: ZombieHandler.Subdue non-client branch runs the core (SP equivalent of Subdue)")
H.check(zh:find("core.release(getPlayer(), zombie)", 1, true) ~= nil,
    "1: ZombieHandler.Release non-client branch runs the core (SP equivalent of Release)")
H.check(sp:find("core.startScene(getPlayer(), args)", 1, true) ~= nil,
    "1: notifyScene SceneStart runs the core in SP (was a silent no-op)")
H.check(sp:find("core.endScene(getPlayer(), args)", 1, true) ~= nil,
    "1: notifyScene SceneEnd runs the core in SP")
H.check(ab:find("core.drain(character, target)", 1, true) ~= nil,
    "1: SP succubus completion runs the core (SP equivalent of Drain)")

-- (2) gate DEFINITIONS live only in SH/ZLCompat (pure) — none in server/.
H.check(compat:find("function ZLCompat.inReach(", 1, true) ~= nil,
    "2: reach gate defined in SH/ZLCompat")
H.check(compat:find("function ZLCompat.inReachSum(", 1, true) ~= nil,
    "2: ask-distance gate defined in SH/ZLCompat")
H.check(compat:find("function ZLCompat.mayEscalate(", 1, true) ~= nil,
    "2: consensual escalation gate defined in SH/ZLCompat")
H.check(compat:find("function ZLCompat.isLivingShell(", 1, true) ~= nil,
    "2: living-shell gate defined in SH/ZLCompat")
H.check(compat:find("function ZLCompat.drainSpent(", 1, true) ~= nil,
    "2: once-per-target drain gate defined in SH/ZLCompat")
H.check(compat:find("function ZLCompat.sceneLeaseHeld(", 1, true) ~= nil,
    "2: scene-lease gate defined in SH/ZLCompat")
H.check(sc:find("local function inReach(", 1, true) == nil,
    "2: server-local inReach definition removed")
H.check(sc:find("local function argsInRange(", 1, true) == nil,
    "2: server-local argsInRange definition removed")
H.check(sc:find("local function livingAlifeShell(", 1, true) == nil,
    "2: server-local livingAlifeShell definition removed")
H.check(sc:find("local function escalateProvoked(", 1, true) == nil,
    "2: server-local escalateProvoked definition removed")
H.check(sc:find("sqA:getZ() ~= sqB:getZ()", 1, true) == nil,
    "2: no inline z/distance comparisons left in server commands")

-- (3) dedicated-server truth is modData written through the core.
H.check(core:find("md.zomboLewdDrained = true", 1, true) ~= nil,
    "3: drain once-marker written to modData via the core")
H.check(core:find("md.zomboLewdSceneLease = true", 1, true) ~= nil,
    "3: scene lease written to modData via the core (SP included)")
H.check(core:find("md.zomboLewdSceneLease = nil", 1, true) ~= nil,
    "3: scene lease cleared through the core")
H.check(sc:find("md.zomboLewdDrained = true", 1, true) == nil,
    "3: server command no longer owns the drained marker")
H.check(core:find("_G.ZomboLewdProjectAlife", 1, true) == nil,
    "3: core never treats the client-only global as truth")
H.check(pa:find("ZomboLewdProjectAlife = Compat", 1, true) ~= nil,
    "3: the client global remains a client-side held-cache, not authority")

-- (4) one implementation per predicate — the old duplicates are gone.
H.check(zh:find("core.isDeadShell(zombie)", 1, true) ~= nil,
    "4: ForceSubdue corpse guard uses the shared predicate")
H.check(pa:find("core.isDeadShell(zombie) == true", 1, true) ~= nil,
    "4: Compat.isCorpse delegates to the shared predicate")
H.check(pa:find("if md.ProjectALifeCorpseOf ~= nil then return true end", 1, true) == nil,
    "4: old inline isCorpse body deleted (no second implementation)")
H.check(ab:find("tmd.zomboLewdDrained = true", 1, true) == nil,
    "4: no inline drained-marker copy in the client completion path")
H.check(tie:find("ZLCompat.sceneLeaseHeld(md)", 1, true) ~= nil,
    "4: dehydrate guard reads the lease via the shared predicate")

-- Hypothesis (a) closure: the re-apply loop must run in SP. isServer() is
-- true in single-player, so the old unconditional guard killed it there.
H.check(zh:find("if isServer() and getPlayer() == nil then return end", 1, true) ~= nil,
    "11a: hold loop skipped only on a dedicated server, runs in SP")
H.check(zh:find("if isServer() then return end", 1, true) == nil,
    "11a: unconditional server early-return removed")
H.check(zh:find('ZombieHandler.Subdue(zombie, nil, { maintain = true })', 1, true) ~= nil,
    "11a: re-apply from the hold loop is maintenance (never provokes)")
H.check(pers:find('ZombieHandler.Subdue(zombie, nil, { maintain = true })', 1, true) ~= nil,
    "11a: post-load persistence re-bind is maintenance (never provokes)")
H.check(sp:find('ZombieHandler.Subdue(zomb, consensual)', 1, true) ~= nil,
    "4: end-of-scene re-tie carries consensual (no re-escalation after consent)")

H.finish()

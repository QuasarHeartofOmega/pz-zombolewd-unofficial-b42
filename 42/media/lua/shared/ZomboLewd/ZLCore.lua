---@diagnostic disable: unnecessary-if
--- ZLCore (u7, problem 11): the single authority core for the four gameplay
-- paths that used to diverge between SP and MP:
--   subdue / startScene (incl. endScene) / drain / release.
--
-- Transport decides WHERE, the core decides WHAT:
--   * SP         — the local process owns the zombie objects and client
--                  commands never run (ServerCommands are dead code there),
--                  so the client paths call this core DIRECTLY.
--   * MP client  — sends the client command (unchanged transport).
--   * MP server  — ZomboLewdServerCommands runs this SAME core and only adds
--                  the network extras (broadcasts, scene relay).
--
-- Hard boundaries:
--   * No sendClientCommand/sendServerCommand here — those stay in transport
--     files (it is what made u3/u6 business logic SP-invisible).
--   * Every gate is DEFINED in ZLCompat (pure) and only applied here, so the
--     same predicate runs in all three worlds.
--   * Engine access is confined to the flag/coords collectors below; all
--     decisions go through ZLCompat so tests/u7_test.lua can unit-test them.
local ZLCompat = require("ZomboLewd/ZLCompat")
local ZombieHandler = require("ZomboLewd/ZomboLewdZombieHandler")

local ZLCore = {}

--------------------------------------------------------------------------------
-- engine-value collectors (the ONLY non-pure code in this file)
--------------------------------------------------------------------------------

--- modData of a character as a plain table, nil when unavailable.
local function modDataOf(zombie)
    if zombie == nil or type(zombie.getModData) ~= "function" then return nil end
    local ok, md = pcall(zombie.getModData, zombie)
    if ok and type(md) == "table" then return md end
    return nil
end

--- Plain booleans the shell predicates need. A method that is missing or
--- whose call fails leaves the field nil = "unknown" (never disqualifies,
--- same fallback the pre-u7 client and server copies used).
local function shellFlags(zombie)
    local flags = {}
    if zombie ~= nil then
        if type(zombie.isDead) == "function" then
            local ok, v = pcall(zombie.isDead, zombie)
            if ok then flags.dead = v == true end
        end
        if type(zombie.isFakeDead) == "function" then
            local ok, v = pcall(zombie.isFakeDead, zombie)
            if ok then flags.fakeDead = v == true end
        end
        if type(zombie.isReanimatedForGrappleOnly) == "function" then
            local ok, v = pcall(zombie.isReanimatedForGrappleOnly, zombie)
            if ok then flags.grappleOnly = v == true end
        end
        -- u7: Speech.alive is now part of the SHARED predicate (see the
        -- justification note in ZLCompat.isLivingShell). When the module is
        -- not present (some dedicated setups) the flag stays nil.
        local root = _G.ProjectALife
        local speech = type(root) == "table" and root.Speech or nil
        if type(speech) == "table" and type(speech.alive) == "function" and zombie ~= nil then
            local ok, alive = pcall(speech.alive, zombie)
            if ok and alive ~= nil then flags.speechAlive = alive == true end
        end
    end
    return flags
end

--- Square coordinates of an IsoCharacter, or nil when there is no square.
local function squareCoords(o)
    if o == nil or type(o.getSquare) ~= "function" then return nil end
    local ok, sq = pcall(o.getSquare, o)
    if not ok or sq == nil or type(sq.getX) ~= "function"
            or type(sq.getY) ~= "function" or type(sq.getZ) ~= "function" then
        return nil
    end
    return sq:getX(), sq:getY(), sq:getZ()
end
ZLCore.modDataOf = modDataOf
ZLCore.shellFlags = shellFlags
ZLCore.squareCoords = squareCoords

--- Command-layer reachability, same gate everywhere (ZLCompat.inReach).
function ZLCore.inReach(a, b, radius)
    local ax, ay, az = squareCoords(a)
    local bx, by, bz = squareCoords(b)
    return ZLCompat.inReach(ax, ay, az, bx, by, bz, radius)
end

--- Unified living/dead shell checks (one implementation for client and server).
function ZLCore.isLivingShell(zombie)
    return ZLCompat.isLivingShell(modDataOf(zombie), shellFlags(zombie))
end
function ZLCore.isDeadShell(zombie)
    return ZLCompat.isDeadShell(modDataOf(zombie), shellFlags(zombie))
end

--------------------------------------------------------------------------------
-- reputation escalation (problem 4) — lives in the core, NOT in the server
-- command file, so SP and MP reach it through the same call.
--------------------------------------------------------------------------------
function ZLCore.escalate(player, zombie, consensual)
    if player == nil then return false end
    if not ZLCompat.mayEscalate(consensual, ZLCore.isLivingShell(zombie)) then return false end
    local root = _G.ProjectALife
    local reputation = type(root) == "table" and root.Reputation or nil
    if type(reputation) == "table" and type(reputation.onPlayerProvoked) == "function" then
        pcall(reputation.onPlayerProvoked, player, zombie)
        return true
    end
    return false
end

--------------------------------------------------------------------------------
-- the four authority paths
--------------------------------------------------------------------------------

--- Tie a zombie/NPC. opts.maintain = pure state re-bind (persistence restore,
-- stand-up re-apply, end-of-scene re-tie): it never provokes reputation, in
-- any world. Player-initiated ties escalate when not consensual.
function ZLCore.subdue(player, zombie, consensual, opts)
    if zombie == nil then return false end
    if type(zombie.isDead) == "function" then
        local ok, dead = pcall(zombie.isDead, zombie)
        if ok and dead == true then return false end
    end
    if player ~= nil and not ZLCore.inReach(player, zombie) then return false end
    if not (type(opts) == "table" and opts.maintain) then
        ZLCore.escalate(player, zombie, consensual)
    end
    ZombieHandler.ForceSubdue(zombie)
    return true
end

--- Untie a zombie/NPC. No death gate here: releasing a dead body is allowed
-- (the old ServerCommands.Release semantics, carried one-to-one).
function ZLCore.release(player, zombie)
    if zombie == nil then return false end
    if player ~= nil and not ZLCore.inReach(player, zombie) then return false end
    ZombieHandler.ForceRelease(zombie)
    return true
end

--- The authority half of a zombie scene start: proximity + escalation + the
-- modData scene lease (dedicated-safe dehydrate marker, u7 requirement C).
-- Mirroring/relay stays in transport (Scene.startZombie on the MP server;
-- SP already animates the local objects directly). Returns false to REFUSE
-- the scene (old ServerCommands.SceneStart inReach veto, kept one-to-one).
function ZLCore.startScene(player, args)
    if args == nil then return false end
    local zombie = ZombieHandler.FindByOnlineId(args.targetId)
    if zombie ~= nil then
        local alive = true
        if type(zombie.isDead) == "function" then
            local ok, dead = pcall(zombie.isDead, zombie)
            alive = not (ok and dead == true)
        end
        if alive then
            if player ~= nil and not ZLCore.inReach(player, zombie) then return false end
            if not args.maintain then
                ZLCore.escalate(player, zombie, args.consensual)
            end
            -- u6 wrote this flag only from the MP server (Scene.startZombie).
            -- In SP nothing did, so the dedicated/Tie guard lost mid-scene
            -- shells; the core writes it in every world.
            local md = modDataOf(zombie)
            if type(md) == "table" then md.zomboLewdSceneLease = true end
        end
    end
    return true
end

--- The authority half of a zombie scene end: drop the lease marker.
function ZLCore.endScene(player, args)
    local zombie = args ~= nil and ZombieHandler.FindByOnlineId(args.targetId) or nil
    if zombie == nil then return false end
    local md = modDataOf(zombie)
    if type(md) == "table" then md.zomboLewdSceneLease = nil end
    return true
end

--- Succubus drain kill. Once-per-target marker + reach gate live here so the
-- MP server handler and the SP completion path share them (requirement:
-- zomboLewdDrained must be a modData flag, not a client-side memory).
-- opts.refuseLivingShell: the MP server passes true (u4 note: with
-- serverHealthScale a ZL kill drops the shell across every client — the kill
-- belongs to A-Life, not ZomboLewd, WHEN OTHER CLIENTS EXIST). SP has no
-- second copy; the live-verified succubus-kill flow must keep working there,
-- so the SP caller omits this opt. Documented asymmetry, not a forked gate.
function ZLCore.drain(player, target, opts)
    if target == nil then return false end
    if type(target.isDead) == "function" then
        local ok, dead = pcall(target.isDead, target)
        if ok and dead == true then return false end
    end
    if player ~= nil and not ZLCore.inReach(player, target) then return false end
    local md = modDataOf(target)
    if md == nil or ZLCompat.drainSpent(md) then return false end
    if type(opts) == "table" and opts.refuseLivingShell
            and ZLCompat.isLivingShell(md, shellFlags(target)) then
        return false
    end
    md.zomboLewdDrained = true
    md.zomboLewdClothes = nil
    pcall(target.setFakeDead, target, true)
    pcall(target.Kill, target, player)
    pcall(target.setVariable, target, "MustDie", false)
    return true
end

_G.ZLCore = ZLCore
return ZLCore

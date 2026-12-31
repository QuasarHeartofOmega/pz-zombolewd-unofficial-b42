-- ZLCompat: pure helpers for the unofficial B42 patch layer. No engine calls here:
-- every function takes plain values so the whole file is unit-testable off-game.
local ZLCompat = {}

ZLCompat.PATCH = "4.0.0-u10"
ZLCompat.MAX_REACH = 1.5          -- tiles, horizontal, same z level
ZLCompat.MAX_WAIT_TICKS = 250     -- matches the escape hatch already used by ZLSexPlay
ZLCompat.REALIGN_DEADZONE = 0.35  -- below this drift do not touch coordinates at all
ZLCompat.REALIGN_SNAP = 0.75      -- above this drift a snap is unavoidable
ZLCompat.GLIDE_K = 0.4
ZLCompat.MAX_RESTORE = 1.0        -- do not yank an actor back further than this

local function num(v) return type(v) == "number" and v == v end

-- Reach gate: nil-safe, z-level aware. Returns ok, reason.
function ZLCompat.reach(ax, ay, az, bx, by, bz, maxDist)
    if not (num(ax) and num(ay) and num(az) and num(bx) and num(by) and num(bz)) then
        return false, "nil"
    end
    if az ~= bz then return false, "zlevel" end
    local dx, dy = ax - bx, ay - by
    if math.sqrt(dx * dx + dy * dy) > (maxDist or ZLCompat.MAX_REACH) then
        return false, "far"
    end
    return true, "ok"
end

-- "none" | "glide" | "snap"
function ZLCompat.realignMode(cx, cy, hx, hy, deadzone, snap)
    if not (num(cx) and num(cy) and num(hx) and num(hy)) then return "none" end
    local dz = deadzone or ZLCompat.REALIGN_DEADZONE
    local sn = snap or ZLCompat.REALIGN_SNAP
    local dx, dy = math.abs(hx - cx), math.abs(hy - cy)
    if dx <= dz and dy <= dz then return "none" end
    if dx > sn or dy > sn then return "snap" end
    return "glide"
end

function ZLCompat.glideStep(c, h, k) return c + (h - c) * (k or ZLCompat.GLIDE_K) end

function ZLCompat.waitExpired(ticks, limit)
    return (ticks or 0) > (limit or ZLCompat.MAX_WAIT_TICKS)
end

-- Target death is allowed ONLY on a completed scene, only with the drain trait,
-- never on abort, never on a remote player.
function ZLCompat.mayDrain(targetIsZombie, hasDrainTrait, completed, aborted)
    if aborted or not completed or not hasDrainTrait or not targetIsZombie then return false end
    return true
end

-- One-shot latch: true exactly once per scene table. Breaks the mutual
-- forceComplete / forceStop recursion between two partner actions.
function ZLCompat.claim(scene)
    if type(scene) ~= "table" or scene.ended then return false end
    scene.ended = true
    return true
end

-- nil means "all tags required"; an explicit false must survive.
function ZLCompat.tagsAll(v) return v ~= false end

-- u3: the drain trait may feed ONLY from a living, never-drained target.
-- Pure helper so the rule is unit-testable off-game.
function ZLCompat.mayFeed(targetDead, targetFakeDead, alreadyDrained, necroScene)
    if targetDead or targetFakeDead or alreadyDrained or necroScene then return false end
    return true
end

-- u4: frame-rate independent stat deltas. Slider rates keep their u3 meaning
-- ("per tick at 60 fps"); dt is real elapsed ms, clamped so a pause/tab-out
-- cannot dump a huge delta into stats. Pure helper, unit-testable off-game.
function ZLCompat.frameDelta(rate, dtMs)
    if type(rate) ~= "number" or rate ~= rate then return 0 end
    if type(dtMs) ~= "number" or dtMs ~= dtMs or dtMs <= 0 then return 0 end
    if dtMs > 250 then dtMs = 250 end
    return rate * (dtMs / 1000) * 60
end
-- u4: nearest candidate to a click point. candidates = { {x=,y=,id=}, ... }.
-- Deterministic: distance first, then numeric id tie-break. nil when none in range.
function ZLCompat.pickNear(candidates, x, y, maxDist)
    if type(candidates) ~= "table" or type(x) ~= "number" or type(y) ~= "number" then return nil end
    local best, bestD, bestId = nil, nil, nil
    for _, c in ipairs(candidates) do
        if type(c) == "table" and type(c.x) == "number" and type(c.y) == "number" then
            local dx, dy = c.x - x, c.y - y
            local d = math.sqrt(dx * dx + dy * dy)
            if d <= (maxDist or 0.5) then
                local id = tonumber(c.id) or math.huge
                if bestD == nil or d < bestD or (d == bestD and id < bestId) then
                    best, bestD, bestId = c, d, id
                end
            end
        end
    end
    return best
end
-- u4: FindByOnlineId cache TTL check (pure).
function ZLCompat.cacheFresh(entry, now, ttl)
    if type(entry) ~= "table" or type(now) ~= "number" then return false end
    return (now - (tonumber(entry.at) or 0)) < (ttl or 1000)
end
-- u4: A-Life shell identity (uid+generation) survives object replacement only
-- when BOTH match; nil==nil is a valid match for non-A-Life zombies.
function ZLCompat.sameIdentity(uidA, genA, uidB, genB)
    return uidA == uidB and genA == genB
end

--------------------------------------------------------------------------------
-- u7 (problem 11): the single source-of-truth gates for SP/MP parity.
-- Every gate the MP server enforced and single-player skipped is defined HERE
-- as a pure function (plain values in, boolean out) so client, dedicated
-- server and SP all share one implementation. ZLCore collects the engine
-- values and calls these.
--------------------------------------------------------------------------------

-- Command-layer proximity radius in tiles (Chebyshev, same z level). Matches
-- the u6 gates that previously lived only in ZomboLewdServerCommands.lua.
ZLCompat.COMMAND_REACH = 3

-- Command reach gate: same z + Chebyshev distance <= radius. Any nil/NaN
-- coordinate fails closed (the old server inReach rejected nil squares).
function ZLCompat.inReach(ax, ay, az, bx, by, bz, radius)
    if not (num(ax) and num(ay) and num(az) and num(bx) and num(by) and num(bz)) then
        return false
    end
    if az ~= bz then return false end
    local r = radius or ZLCompat.COMMAND_REACH
    return math.abs(ax - bx) <= r and math.abs(ay - by) <= r
end

-- Ask-distance gate for player-player proposals (Build 41-era semantics):
-- Manhattan sum, z-agnostic. Kept separate from inReach on purpose: swapping
-- the metric would silently change how far apart two players may propose.
function ZLCompat.inReachSum(ax, ay, bx, by, maxSum)
    if not (num(ax) and num(ay) and num(bx) and num(by)) then return true end
    local s = maxSum or 12
    return math.abs(ax - bx) + math.abs(ay - by) <= s
end

-- A-Life body marker (mirrors the old client-side Compat.isCorpse gate):
-- a body only counts when it carries Project A-Life ownership marks at all.
local function alifeBody(md)
    return type(md) == "table"
        and (md.ProjectALifeOwned == true or md.ProjectALifeUID ~= nil
            or md.ProjectALifeCorpseOf ~= nil)
end

-- Dead/corpse-like A-Life body — the ONE definition of what the old
-- client-side Compat.isCorpse computed (CorpseOf marker, isDead, fake-dead,
-- grapple reanimation, Speech.alive()==false). flags carries plain booleans;
-- a nil field means "method missing / call failed" and NEVER disqualifies,
-- exactly like the pcall fallbacks in the two old implementations.
--   flags = { dead=, fakeDead=, grappleOnly=, speechAlive= }
function ZLCompat.isDeadShell(md, flags)
    if not alifeBody(md) then return false end
    if md.ProjectALifeCorpseOf ~= nil then return true end
    local f = flags or {}
    if f.dead == true then return true end
    if f.fakeDead == true then return true end
    if f.grappleOnly == true then return true end
    if f.speechAlive == false then return true end
    return false
end

-- Living A-Life shell — the ONE definition replacing the old server-side
-- livingAlifeShell(). u7 note on Speech.alive: the client-side isCorpse
-- consulted Speech.alive, the server-side copy did not. The divergence was an
-- oversight, not policy: a body A-Life's Speech reports as dead is not a
-- living shell for escalation or drain either. The flag therefore feeds this
-- predicate too; when Speech is unavailable (dedicated without that module,
-- flag nil) behaviour is identical to the old server copy.
function ZLCompat.isLivingShell(md, flags)
    if type(md) ~= "table" then return false end
    if md.ProjectALifeOwned ~= true and md.ProjectALifeUID == nil then return false end
    if md.ProjectALifeCorpseOf ~= nil then return false end
    local f = flags or {}
    if f.dead == true then return false end
    if f.fakeDead == true then return false end
    if f.grappleOnly == true then return false end
    if f.speechAlive == false then return false end
    return true
end

-- Reputation escalation gate (problem 4): a FORCED (not consensual) action
-- against a LIVING shell provokes Reputation.onPlayerProvoked. Maintenance
-- re-binds are filtered out by the caller (ZLCore), never here.
function ZLCompat.mayEscalate(consensual, isShell)
    if consensual then return false end
    return isShell == true
end

-- Scene lease marker (u6 transport, u7: written through ZLCore so SP and the
-- dedicated server share it). modData, not a client global — requirement C.
function ZLCompat.sceneLeaseHeld(md)
    return type(md) == "table" and md.zomboLewdSceneLease == true
end

-- Once-per-target drain marker, modData-based (dedicated-safe).
function ZLCompat.drainSpent(md)
    return type(md) == "table" and md.zomboLewdDrained == true
end

-- u10: детерминированный ключ player-player сцены (меньший id первым).
function ZLCompat.sceneKey(a, b)
    a, b = tonumber(a) or 0, tonumber(b) or 0
    if a > b then a, b = b, a end
    return a .. "_" .. b
end

_G.ZLCompat = ZLCompat
return ZLCompat

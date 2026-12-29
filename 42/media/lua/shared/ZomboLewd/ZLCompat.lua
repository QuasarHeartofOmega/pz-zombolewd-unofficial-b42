-- ZLCompat: pure helpers for the unofficial B42 patch layer. No engine calls here:
-- every function takes plain values so the whole file is unit-testable off-game.
local ZLCompat = {}

ZLCompat.PATCH = "4.0.0-u3"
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

_G.ZLCompat = ZLCompat
return ZLCompat

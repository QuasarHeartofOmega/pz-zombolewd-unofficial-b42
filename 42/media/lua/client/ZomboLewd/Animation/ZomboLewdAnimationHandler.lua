---@diagnostic disable: unnecessary-if
---@diagnostic disable: assign-type-mismatch
-- Dependencies
require "TimedActions/ISBaseTimedAction"
require "TimedActions/ISTimedActionQueue"

-- AnimationHandler: collects event modules and registered callbacks
-- В 42.13 добавлен complete, куда переехала большая часть функций из perform
local AnimationHandler = {
    EventMarkerModules = {},
    ActionEvents = {
        Perform      = {},
        Complete     = {},
        WaitToStart  = {},
        Start        = {},
        Stop         = {},
        Update       = {}
    }
}

-- Aliases for global tables
local ISBaseTimedAction    = ISBaseTimedAction
local ISTimedActionQueue   = ISTimedActionQueue
local luautils             = luautils
local ignoredKeyframeNames = {}
local ZLCompat             = require("ZomboLewd/ZLCompat")
local ZLCore               = require("ZomboLewd/ZLCore")

-- Derive our custom action
local ISAnimationAction = ISBaseTimedAction:derive("ISZomboLewdAnimationAction")

--------------------------------------------------------------------------------
-- Global helper: temporarily disable player inputs (direction, aiming, movement)
-- Change: attached to AnimationHandler instead of a stray global function.
--------------------------------------------------------------------------------
function AnimationHandler.selfDisable(player, disable)
    DebugLog.log("[Zombolewd] /AnimationHandler.selfDisable/")
    player:setIgnoreInputsForDirection(disable)
    player:setAuthorizeMeleeAction(not disable)
    player:setIgnoreAimingInput(disable)
    player:setCanShout(not disable)
    player:setBlockMovement(disable)
end

--------------------------------------------------------------------------------
-- AssignPositions: deterministically hands each actor one position template of
-- the animation. Scene participants and remote viewers must all run the exact
-- same assignment so every actor ends up in the same slot on every screen.
--------------------------------------------------------------------------------
function AnimationHandler.AssignPositions(actors, animationData)
    local available = {}
    for _, posData in ipairs(animationData.actors or {}) do
        table.insert(available, posData)
    end

    -- u10: в MP player-player порядок актёров ЕДИН на всех экранах — по onlineId.
    -- Зомби/SP не трогаем: там порядок вызова и так один.
    local order = {}
    for _, a in ipairs(actors) do table.insert(order, a) end
    local netPlayers = isClient()
    if netPlayers then
        for _, a in ipairs(order) do
            if type(a.isZombie) == "function" and a:isZombie() then netPlayers = false break end
            local ok, id = pcall(a.getOnlineID, a)
            if not ok or type(id) ~= "number" or id < 0 then netPlayers = false break end
        end
    end
    if netPlayers then
        table.sort(order, function(a, b) return a:getOnlineID() < b:getOnlineID() end)
    end

    local assigned, slotOf = {}, {}
    for _, actor in ipairs(order) do
        local gender = actor:isFemale() and "Female" or "Male"
        local chosen, chosenIdx
        for p = #available, 1, -1 do
            local posInfo = available[p]
            if not (gender == "Female" and posInfo.gender == "Male") then
                chosen = table.remove(available, p); chosenIdx = p; break
            end
        end
        if not chosen and #available > 0 then
            chosen = table.remove(available); chosenIdx = #available + 1
        end
        if chosen then assigned[actor] = chosen; slotOf[actor] = chosenIdx end
    end
    return assigned, slotOf   -- второй возврат старые вызовы игнорируют
end

--- Safe position template when the animation data is somehow empty.
function AnimationHandler.FallbackPos(actor, animationData)
    local first = animationData.actors and animationData.actors[1]
    if first then return first end
    return {
        gender = actor:isFemale() and "Female" or "Male",
        stages = { { perform = "Idle", duration = ZomboLewdConfig.DefaultSexDuration } },
    }
end

--------------------------------------------------------------------------------
-- PlayVisual: renderer-only playback used in multiplayer to mirror a scene on
-- clients that do not control the actors. We only drive the bump/animation
-- state, never positions nor timed actions (remote actor movement is
-- server-authoritative and would be overwritten anyway).
--------------------------------------------------------------------------------
function AnimationHandler.PlayVisual(actors, animationData)
    if not actors or #actors == 0 or not animationData then return false end
    local assigned = AnimationHandler.AssignPositions(actors, animationData)
    for _, actor in ipairs(actors) do
        local posInfo = assigned[actor]
        if actor and posInfo and actor.setBumpType and posInfo.stages[1].perform then
            actor:setBumpType(posInfo.stages[1].perform)
        end
    end
    return true
end

-- u8: spread reverted to 0 (shared origin, as in original 4.0). The animation
-- assets already encode the pair's relative pose; the u7 0.4-tile spread on
-- top of it produced the "extreme offset" regression.
-- u10: направление из вектора «лицом к партнёру» и противоположное направление.
local function dirFromVector(dx, dy)
    local D = IsoDirections
    if type(D) ~= "table" or type(dx) ~= "number" or type(dy) ~= "number" then return nil end
    local ax, ay = math.abs(dx), math.abs(dy)
    if ax < 0.35 then return dy < 0 and D.N or D.S end
    if ay < 0.35 then return dx < 0 and D.W or D.E end
    if dx > 0 then return dy < 0 and D.NE or D.SE end
    return dy < 0 and D.NW or D.SW
end

local function oppositeDir(dir)
    local D = IsoDirections
    if type(D) ~= "table" or dir == nil then return nil end
    if dir == D.N then return D.S end
    if dir == D.S then return D.N end
    if dir == D.E then return D.W end
    if dir == D.W then return D.E end
    if dir == D.NE then return D.SW end
    if dir == D.SW then return D.NE end
    if dir == D.NW then return D.SE end
    if dir == D.SE then return D.NW end
    return nil
end

local DEFAULT_SPREAD = 0

-- Unit vector of an IsoDirections value. B42 exposes the enum constants; the
-- (0,1) fallback keeps the spread deterministic if the enum is unavailable.
local function facingUnit(dir)
    local D = IsoDirections
    if type(D) == "table" and dir ~= nil then
        if dir == D.N then return 0, -1 end
        if dir == D.S then return 0, 1 end
        if dir == D.E then return 1, 0 end
        if dir == D.W then return -1, 0 end
        local d = math.sqrt(0.5)
        if dir == D.NE then return d, -d end
        if dir == D.NW then return -d, -d end
        if dir == D.SE then return d, d end
        if dir == D.SW then return -d, d end
    end
    return 0, 1
end

-- u9: engine truth about ownership. A remote player is never walked, snapped
-- or realigned by this client; zombies and local co-op partners are excluded.
local function isRemoteActor(a)
    if not a then return false end
    if type(a.isZombie) == "function" and a:isZombie() then return false end
    if not (isClient() or isServer()) then return false end
    if a == getPlayer() then return false end
    if type(a.isLocalPlayer) == "function" then return not a:isLocalPlayer() end
    return true
end
AnimationHandler.isRemoteActor = isRemoteActor

--------------------------------------------------------------------------------
-- Play: orchestrates one scene across multiple actors.
-- visualOther (optional): actors[2..] are remote players (they are rendered
-- with a bump animation only — no walk, no timed action, no position writes).
--------------------------------------------------------------------------------
function AnimationHandler.Play(worldObjects, actors, animationData, disableCancel, disableWalk, callbacks, visualOther, sceneSync)
    DebugLog.log("[Zombolewd] /AnimationHandler.Play/")

    disableWalk   = disableWalk or false
    disableCancel = disableCancel or false
    visualOther   = visualOther or false
    -- u9: a non-local partner is visual-only even when the caller forgot the flag.
    if actors[2] and isRemoteActor(actors[2]) then visualOther = true end

    -- u2: a stale id from a debug row or a relay must not reach AssignPositions.
    if type(animationData) ~= "table" or type(animationData.actors) ~= "table" then
        DebugLog.log("[ZomboLewd] Play refused: no animation data")
        return false
    end

    -- Must have at least one actor
    if #actors < 1 then
        DebugLog.log("Error: AnimationHandler.Play requires ≥1 actor")
        return
    end

    -- First actor cannot be a zombie
    if actors[1]:isZombie() then
        DebugLog.log("Error: 1st actor cannot be a zombie")
        return
    end

    -- If second actor is a zombie, skip the walk-to-phase
    if actors[2] and actors[2]:isZombie() then
        disableWalk = true
        DebugLog.log("Actor 2 is zombie")
    end

    -- Remote partners are never walked/teleported: their position is server-authoritative
    if visualOther and actors[2] then
        disableWalk = true
    end

    -- Move non-primary actors into position
    if not disableWalk then
        for _, actor in ipairs(actors) do
            if actor ~= actors[1] and not isRemoteActor(actor) then
                local success = luautils.walkAdj(actor, actors[1]:getSquare(), true)
                if not success then return end
            end
        end
    end

    -- u2: reach gate AFTER the walk phase. In u1 it ran before walkAdj, so any target
    -- that needed approaching was refused before the walk could happen.
    do
        local a = actors[1]
        for i = 2, #actors do
            local b = actors[i]
            -- u8: player-player scenes use the server AcceptSex radius
            -- (COMMAND_REACH, Chebyshev<=3 on server); zombie scenes keep 1.5.
            local maxDist = visualOther and ZLCompat.COMMAND_REACH or nil
            -- u9: remote partners use the very same predicate as the server gate.
            local ok, why
            if isRemoteActor(b) then
                -- u10: те же КВАДРАТЫ, что на сервере — отказ симметричен на обоих клиентах
                ok = ZLCore.inReach(a, b)
                if not ok then why = "remote partner beyond COMMAND_REACH" end
            else
                ok, why = ZLCompat.reach(a:getX(), a:getY(), a:getZ(), b:getX(), b:getY(), b:getZ(), maxDist)
            end
            if not ok then
                DebugLog.log("[ZomboLewd] scene refused, actor " .. i .. " out of reach: " .. tostring(why))
                if HaloTextHelper and not a:isZombie() then
                    HaloTextHelper.addBadText(a, getText("IGUI_Phrase_out_of_reach"))
                end
                return false
            end
        end
    end

    -- Stable scene coordinates: use the tile centers instead of the live
    -- (moving/lerped) actor coordinates so the couple doesn't drift frame by frame.
    -- u10: общий origin из серверного relay (player-player MP); иначе — как было.
    local originX, originY, originZ, originDir
    if type(sceneSync) == "table" and type(sceneSync.x) == "number" then
        originX, originY, originZ = sceneSync.x, sceneSync.y, sceneSync.z
        originDir = dirFromVector(sceneSync.faceDx, sceneSync.faceDy) or actors[1]:getDir()
    else
        local originSquare = actors[1]:getSquare() or actors[1]:getCell()
        originX, originY, originZ = originSquare:getX() + 0.5, originSquare:getY() + 0.5, originSquare:getZ()
        originDir = actors[1]:getDir()
    end
    local queuedActions = {}

    -- Assign each actor to a valid position (deterministic across clients so
    -- remote scenes show the same slot per actor everywhere)
    local assigned, slotOf = AnimationHandler.AssignPositions(actors, animationData)

    -- Remote partners: render them with a bump animation, they never get a
    -- timed action or any position write (server owns them)
    -- u10: bump партнёра ставится в тик старта своей анимации (start()), не в Play.
    local remoteBumps = {}
    if visualOther then
        for i = 2, #actors do
            local actor = actors[i]
            local posInfo = assigned[actor]
            if actor and posInfo and posInfo.stages[1].perform then
                table.insert(remoteBumps, { actor = actor, anim = posInfo.stages[1].perform })
            end
        end
    end

    for idx, actor in ipairs(actors) do
        if visualOther and idx > 1 then
            -- Remote actor: already rendered above, skip timed action creation
        else
            local assignedPos = assigned[actor] or AnimationHandler.FallbackPos(actor, animationData)

            -- Per-anim fine tuning is optional; honored if present.
            -- u7: when the anim config sets no offset, spread the actors
            -- symmetrically along the facing (partner in front of actor 1)
            -- instead of collapsing them onto one point. Solo scenes get t=0.
            local offset = assignedPos.offset
            if offset == nil then
                local fx, fy = facingUnit(originDir)
                local t = (idx - (#actors + 1) / 2) * DEFAULT_SPREAD
                offset = { x = fx * t, y = fy * t }
            end

            -- Instantiate the timed action
            local action = ISAnimationAction:new()
            action.character        = actor
            action.animation        = assignedPos.stages[1].perform
            action.stopOnWalk       = false
            action.stopOnRun        = true
            action.ignoreHandsWounds= true
            action.maxTime          = assignedPos.stages[1].duration or ZomboLewdConfig.DefaultSexDuration
            action.ended            = false
            action.completed        = false
            action.currentStage     = 1
            action.originalPos      = { x = actor:getX(), y = actor:getY(), z = actor:getZ() }
            action.originActor      = actors[1]
            -- Every actor holds a fixed position relative to the scene origin.
            -- This keeps the couple aligned and prevents the zombie from sliding
            -- away when its server-side AI tries to move it.
            action.holdPos          = { x = originX + (offset.x or 0), y = originY + (offset.y or 0), z = originZ }
            action.scenePosition    = { x = originX, y = originY, z = originZ }
            local facing = originDir
            if sceneSync and slotOf and slotOf[actor] == 2 then
                facing = oppositeDir(originDir) or originDir   -- слоты смотрят друг на друга
            end
            action.sceneFacing    = (#actors > 1) and facing or nil
            -- u3: initial placement. Without a snap the pair starts up to the
            -- walk residue apart and the 0.35 deadzone never corrects it.
            if not (visualOther and idx > 1) then
                if not (isClient() and actor:isZombie()) and not isRemoteActor(actor) then
                    actor:setX(action.holdPos.x)
                    actor:setY(action.holdPos.y)
                    actor:setZ(action.holdPos.z)
                    if action.sceneFacing then actor:setDir(action.sceneFacing) end
                end
            end
            action.waitingStarted   = false
            action.callbacks        = callbacks
            action.otherActions     = #actors > 1 and queuedActions
            action.remoteBumps     = remoteBumps

            if disableCancel then
                action.stopOnRun  = false
                action.stopOnAim  = false
            end

            table.insert(queuedActions, action)
        end
    end
    DebugLog.log("Activating actions...")
    -- Activate all actions simultaneously
    for i = 1, #queuedActions do
        local act = queuedActions[i]
        DebugLog.log(string.format("Activate action [%d]", i))
        if disableWalk and not act.character:isZombie() then            
            ISTimedActionQueue.clear(act.character)
        end

        if act.character:isZombie() then
            -- u3: bump is armed by the partner's start() (same-tick barrier).
            DebugLog.log(string.format("Queueing [%d] zombie action, bump deferred to partner start %s", i, act.animation))
        else
            DebugLog.log(string.format("Queueing [%d] player action via ISTimedActionQueue anim %s", i, act.animation))
            ISTimedActionQueue.add(act)
        end
    end

    return queuedActions
end

--------------------------------------------------------------------------------
-- ISAnimationAction overrides
--------------------------------------------------------------------------------

function ISAnimationAction:isValid()
    return true  -- Always keep running
end

function ISAnimationAction:waitToStart()
    DebugLog.log("[Zombolewd] /ISAnimationAction:waitToStart/")    
    -- u10: барьер старта — ждём серверный SceneGo (оба клиента готовы)
    if self.holdUntilGo then
        self.waitTicks = (self.waitTicks or 0) + 1
        if ZLCompat.waitExpired(self.waitTicks, 360) then   -- ~6 с при 60 fps
            DebugLog.log("[ZomboLewd] SceneGo timeout, aborting scene")
            self:forceStop()
        end
        return true
    end
    local continue = self.character:shouldBeTurning()
    -- u1: bounded wait. A partner that never starts (declined consent, not loaded,
    -- remote half not queued) must not lock this actor in an endless facing loop.
    self.waitTicks = (self.waitTicks or 0) + 1
    if ZLCompat.waitExpired(self.waitTicks) then
        -- u2: false means START -> it began a solo scene with an absent partner.
        DebugLog.log("[ZomboLewd] waitToStart expired, cancelling scene")
        self:forceStop()
        return true
    end
    if self.character:isZombie() then
        DebugLog.log("fix waitToStart for zombie 1st char")   
        return false
    end
    if self.otherActions then
        for _, other in ipairs(self.otherActions) do
            if other.character ~= self.character then
                self.character:faceThisObject(other.character)
                if not other.waitingStarted or other.character:shouldBeTurning() then
                    continue = true
                    if other.character:isZombie() then
                        DebugLog.log("fix waitToStart for zombie 2nd char")   
                        other.character:getEmitter():stopAll()
                        other.character:faceThisObject(self.character)
                        return false    
                    end
                end                    
            end
        end
    end

    --штука ниже в этой и аналогичных функциях позволяет встраивать в неё сторонний код по аналогии с файлом ApplyBasicTraits.lua 
    if self.callbacks and self.callbacks.WaitToStart then
        self.callbacks.WaitToStart(self)
    end
    for _, cb in ipairs(AnimationHandler.ActionEvents.WaitToStart) do
        cb(self)
    end

    return continue
end


-- Re-align an actor to its hold position only when it has drifted,
-- instead of writing coordinates every frame. This reduces the fighting
-- between the animation system and the server-side AI that used to make
-- coordinates end up slightly wrong.
local function realignActor(character, holdPos, facing)
    if isRemoteActor(character) then return end
    -- holdPos как правило позиция исходного персонажа
    if holdPos then
        local cx, cy, cz = character:getX(), character:getY(), character:getZ()
        local dz = math.abs(holdPos.z - cz)
        -- u8: deadzone back to 0.05 — the u7 0.2 zone ignored physics push-apart
        -- and models never returned to pose; the 0.35 snap threshold is kept.
        local mode = ZLCompat.realignMode(cx, cy, holdPos.x, holdPos.y, 0.05, 0.35)
        if mode == "snap" then
            character:setX(holdPos.x)
            character:setY(holdPos.y)
        elseif mode == "glide" then
            character:setX(ZLCompat.glideStep(cx, holdPos.x))
            character:setY(ZLCompat.glideStep(cy, holdPos.y))
        elseif dz > 0.05 then
            character:setZ(holdPos.z)
        end
    end
    if facing and character:getDir() ~= facing then
        character:setDir(facing)
    end
end

function ISAnimationAction:update()
    --DebugLog.log("[Zombolewd] /ISAnimationAction:update/") --здесь и ниже отключено так как слишком часто спамит в логи   
    realignActor(self.character, self.holdPos, self.sceneFacing)

    if self.callbacks and self.callbacks.Update then
        self.callbacks.Update(self)
    end
    for _, cb in ipairs(AnimationHandler.ActionEvents.Update) do
        cb(self)
    end

    -- Abort if any companion action is missing
    for _, other in ipairs(self.otherActions or {}) do   
        if other.character:isZombie() then
            --DebugLog.log("other character is Zombie. Setting facing and position")
            realignActor(other.character, other.holdPos or other.scenePosition, other.sceneFacing)
            -- Re-assert the scene bump pose: AI state transitions (e.g. onground /
            -- getup after a necro reanimate) clear bumpType, which would leave the
            -- zombie/corpse in its idle pose while only the player animates.
            -- u3: a stalled bump keeps its string; key on BumpDone (completion
            -- signal), not string equality, or the pose never re-arms.
            if other.character:getVariableBoolean("AnimInProgress") then
                local bumped = other.character:getVariableBoolean("BumpDone")
                if other.character:getBumpType() ~= other.animation or bumped then
                    other.character:setBumpType(other.animation)
                    if bumped then other.character:setVariable("BumpDone", false) end
                end
            end
        else              
            if other.character ~= self.character and not ISTimedActionQueue.hasAction(other) then
                self:forceStop()                
            end
        end    
    end

    if not self.character:getCharacterActions():contains(self.action) then
        if not self.character:isZombie() then
            self:forceStop()
        end
    end
end

function ISAnimationAction:perform()
    self.character:getModData().zomboLewdSexScene = nil

    if self.callbacks and self.callbacks.Perform then
        self.callbacks.Perform(self)
    end

    for _, cb in ipairs(AnimationHandler.ActionEvents.Perform) do
        cb(self)
    end

    if self.character:isZombie() then
        self.character:setBumpType(self.animation)        
    else
        ISBaseTimedAction.perform(self)
    end
end

function ISAnimationAction:complete()
    DebugLog.log("[Zombolewd] /ISAnimationAction:complete/")
    -- u2: one-shot completion; partners drive each other via forceComplete/forceStop.
    if not ZLCompat.claim(self) then return end
    self.completed = true
    if not self.character:isZombie() then
        AnimationHandler.selfDisable(self.character, false)
    end
    for _, other in ipairs(self.otherActions or {}) do
        if other.character ~= self.character then
            if other.character:isZombie() then
                if other.character:getVariableBoolean("ZomboLewdNecroScene") then
                    -- Corpse scene: cleanup() restores the corpse state itself.
                elseif other.character:getModData().isSubdued then
                    other.character:setBumpType("onback")
                else
                    other.character:knockDown(false)
                end
            else
                if not other.ended then other:forceComplete() end
            end
        end
    end

    -- u1: the drain trait resolves only on a completed scene. ApplyBasicTraits keeps
    -- ownership of the trait check; this flag is the completion signal it must read.
    self.character:getModData().zomboLewdSceneCompleted = true

    -- u1: restoring a stale start position yanked the actor across the room (most
    -- visible on solo actions). Restore only when the actor is still near it.
    if self.originalPos then
        local okBack = ZLCompat.reach(self.character:getX(), self.character:getY(), self.character:getZ(),
            self.originalPos.x, self.originalPos.y, self.originalPos.z, ZLCompat.MAX_RESTORE)
        if okBack then
            self.character:setX(self.originalPos.x)
            self.character:setY(self.originalPos.y)
            self.character:setZ(self.originalPos.z)
        end
    end

    if self.callbacks and self.callbacks.Complete then
        self.callbacks.Complete(self)
    end
    for _, cb in ipairs(AnimationHandler.ActionEvents.Complete) do
        cb(self)
    end
end

function ISAnimationAction:stop()
    DebugLog.log("[Zombolewd] /ISAnimationAction:stop/")    
    -- u2: one-shot. Never re-run the abort branch on an already finished scene.
    if not ZLCompat.claim(self) then return end
    if not self.character:isZombie() then
        AnimationHandler.selfDisable(self.character, false)
    end
    for _, other in ipairs(self.otherActions or {}) do
        if other.character ~= self.character then
            DebugLog.log("fix stop for zombie 2nd char") 
            if other.character:isZombie() then
                -- other.character:setBumpDone() -- пишет ошибку
                other.character:getEmitter():stopAll()
                if other.character:getVariableBoolean("ZomboLewdNecroScene") then
                    -- Corpse scene: cleanup() restores the corpse state itself.
                elseif other.character:getVariableBoolean("MustDie") then    
                    -- u1: stop() is the ABORT path (cancel, forceStop, queue loss).
                    -- Killing here executed the drain trait on failed scenes.
                    other.character:setVariable("MustDie", false)
                else
                    if other.character:getVariableBoolean("isSubdued") then
                        other.character:setBumpType("onback")
                    else
                        other.character:knockDown(false)
                    end
                end
            else
                if not other.ended then other:forceStop() end
            end
        end
    end

    self.character:getModData().zomboLewdSexScene = nil

    if self.callbacks and self.callbacks.Stop then
        self.callbacks.Stop(self)
    end
    for _, cb in ipairs(AnimationHandler.ActionEvents.Stop) do
        cb(self)
    end

    if self.character:isZombie() then
        DebugLog.log("fix stop for zombie 1st char") 
        -- self.character:setBumpDone() (пишет ошибку)
        self.character:getEmitter():stopAll()
        if self.character:getModData().isSubdued then
            self.character:setBumpType("onback")
        else
            self.character:knockDown(false)
        end
    else        
        ISBaseTimedAction.stop(self)
    end
end


function ISAnimationAction:start()
    DebugLog.log("[Zombolewd] /ISAnimationAction:start/")
    if self.callbacks and self.callbacks.Start then
        self.callbacks.Start(self)
    end
    for _, cb in ipairs(AnimationHandler.ActionEvents.Start) do
        cb(self)
    end

    self.waitingStarted = true
    self.action:setTime(self.maxTime)
    self:setActionAnim(self.animation)
    self:setOverrideHandModels(nil, nil)
    -- u3: start barrier. The zombie bump used to be set in Play() (instant)
    -- while the player started later via the queue -> lag. Arm the partner bump
    -- in the SAME tick the player animation starts. (The old "collision
    -- suppression" claim here was false; u7 fixes jitter via spread+deadzone.)
    if not self.character:isZombie() then
        AnimationHandler.selfDisable(self.character, true)
        for _, other in ipairs(self.otherActions or {}) do
            if other.character ~= self.character and other.character:isZombie() then
                other.character:setBumpType(other.animation)
                other.waitingStarted = true
            end
        end
        -- u10: bump удалённого партнёра — в тот же тик, что и старт своей анимации
        for _, rb in ipairs(self.remoteBumps or {}) do
            if rb.actor and rb.actor.setBumpType then rb.actor:setBumpType(rb.anim) end
        end
    end

    self.character:getModData().zomboLewdSexScene = true
    if self.character:isZombie() then
        DebugLog.log("fix start for zombie")     
        self.character:setBumpType(self.animation)
        -- u2: modData.task belongs to third-party AI mods and may be absent.
        local md = self.character:getModData()
        if type(md.task) == "table" then md.task.state = "WORKING" end
    end
end

function ISAnimationAction:animEvent(event, parameter)
    DebugLog.log("[Zombolewd] /ISAnimationAction:animEvent/")
    if not AnimationHandler.EventMarkerModules[event] and not ignoredKeyframeNames[event] then
        -- u2: require() THROWS on a missing module. Unknown keyframes must be ignored.
        local ok, mod = pcall(require, string.format("ZomboLewd/Animation/Events/%s", event))
        if ok and type(mod) == "function" then
            AnimationHandler.EventMarkerModules[event] = mod
        else
            ignoredKeyframeNames[event] = true
            DebugLog.log(string.format("ZomboLewd - Ignoring %s events from now on", event))
        end
    end

    if AnimationHandler.EventMarkerModules[event] then
        AnimationHandler.EventMarkerModules[event](self, parameter)
    elseif not ignoredKeyframeNames[event] then
        ignoredKeyframeNames[event] = true
        DebugLog.log(string.format("ZomboLewd - Ignoring %s events from now on", event))
    end
end

function ISAnimationAction:new()
    DebugLog.log("[Zombolewd] /ISAnimationAction:new/")
    local obj = {}
    setmetatable(obj, self)
    return obj
end

return AnimationHandler
---@diagnostic disable: unnecessary-if
--- Shared cut of the "sex with a zombie" flow used both by the context menu
-- (ZLRapeZombie) and the E-key quick action (ZomboLewdKeyHandler).
-- NOTE: we require the leaf modules directly (not "ZomboLewd/ZomboLewd")
-- because ZomboLewd.lua requires this module at load time — that would create
-- a circular require.
require "TimedActions/ISTimedActionQueue"

local AnimationUtils  = require("ZomboLewd/Animation/ZomboLewdAnimationUtils")
local AnimationHandler = require("ZomboLewd/Animation/ZomboLewdAnimationHandler")
local ZombieHandler    = require("ZomboLewd/ZomboLewdZombieHandler")
local ClothHandler     = require("ZomboLewd/ZomboLewdClothHandler")
local ZLCompat         = require("ZomboLewd/ZLCompat")

local ZLSexPlay = {}

local activeSexScenes = {}

local DefaultPositions = {
    "Oral",
    "Intercourse",
    "Consent",
}

--- Notify the (dedicated) server about scene lifecycle so it can mirror the
-- zombie animation to every other client and keep it alive server-side.
-- u7 (problems 11 + 4): in SP this used to be a silent no-op — client commands
-- never reach ServerCommands in single-player, so every business side effect
-- that lived there (reputation escalation, scene lease) was MP-only. Now the
-- SP branch calls the SHARED AUTHORITY CORE directly (goal A: transport decides
-- where, the core decides what). It is deliberately NOT a loopback into
-- ServerCommands (goal D forbidden): those handlers carry network transport
-- (broadcasts, relay) and resolve targets by command args.
local function notifyScene(command, args)
    if isClient() then
        sendClientCommand(getPlayer(), ZomboLewdConfig.CommandName, command, args)
        return
    end
    local core = _G.ZLCore
    if core == nil then return end
    if command == "SceneStart" then
        core.startScene(getPlayer(), args)
    elseif command == "SceneEnd" then
        core.endScene(getPlayer(), args)
    end
    -- NecroStart/NecroEnd keep no SP analogue: their whole job is to keep the
    -- SERVER copy of a networked body from being culled mid-scene (reanimate +
    -- zomboLewdNecroLease); in SP the single local object is already the
    -- authority and the scene runner drives it directly.
end

-- u6: nil-safe option read (same pattern as ApplyBasicTraits): ModOptions may
-- be unregistered at call time, so every lookup falls back to a default.
local function getOptionValue(name, default)
    if type(PZAPI) ~= "table" or type(PZAPI.ModOptions) ~= "table" then return default end
    local ok, opts = pcall(PZAPI.ModOptions.getOptions, PZAPI.ModOptions, "ZomboLewdFramework")
    if not ok or opts == nil or type(opts.getOption) ~= "function" then return default end
    local okOpt, opt = pcall(opts.getOption, opts, name)
    if not okOpt or opt == nil or type(opt.getValue) ~= "function" then return default end
    local okVal, value = pcall(opt.getValue, opt)
    if not okVal or value == nil then return default end
    return value
end

--- Tell whether the given player is already inside a sex scene.
function ZLSexPlay.isBusy(player)
    if not player then return false end
    if activeSexScenes[player] ~= nil then return true end
    -- u1: a bare variable can survive an aborted scene; trust it only while this
    -- client actually holds a queued animation action for the character.
    if player:getVariableBoolean("AnimInProgress") then
        if ISTimedActionQueue.hasActionType(player, "ISZomboLewdAnimationAction") then return true end
        player:setVariable("AnimInProgress", false)
    end
    return false
end

--------------------------------------------------------------------------------
-- u7 (problem 7b): the busy latch has ONE owner and is taken SYNCHRONOUSLY.
-- Before u7 activeSexScenes[player] was written inside the animation's Start
-- callback, i.e. only once the scene really began. Between entering the scene
-- runner and Start (approach phase, waitToStart, queue delay) isBusy() stayed
-- false, so a second E press started a competing scene and destroyed the first
-- one. The latch is now taken when the runner is entered and released by the
-- scene's own teardown, on every outcome (start, refusal, abort).
--------------------------------------------------------------------------------

--- Take the latch for `scene`. False when the player already owns a scene.
local function latchScene(player, scene)
    if player == nil or scene == nil then return false end
    if activeSexScenes[player] ~= nil then return false end
    activeSexScenes[player] = scene
    return true
end

--- Release the latch, but only if `scene` is still its owner: a teardown of an
-- old scene must never free a scene that started after it.
local function unlatchScene(player, scene)
    if activeSexScenes[player] == scene then activeSexScenes[player] = nil end
end

-- u2: single busy-state owner. The context menu used to keep its own table.
-- u7 (7b): the public entry points delegate to the latch helpers above, so
-- activeSexScenes has exactly one writer and one owner-aware unwriter.
function ZLSexPlay.markBusy(player, scene) return latchScene(player, scene) end
function ZLSexPlay.clearBusy(player, scene)
    -- scene omitted = unconditional clear (kept for callers/tests without a scene
    -- table); the scene runner always passes its own scene.
    if scene == nil then activeSexScenes[player] = nil return end
    unlatchScene(player, scene)
end

--- Stop an ongoing sex scene for a player (used by other modules/tests).
function ZLSexPlay.abort(player)
    local scene = activeSexScenes[player]
    if scene and scene.action then
        scene.action:forceStop()
    elseif scene and not scene.started then
        -- u7 (7b): latched but never started -> no side effect touched the
        -- target yet, so dropping the latch is the complete unwind.
        unlatchScene(player, scene)
    end
end

--- Check whether the player carries a rope (primary/secondary hand or inventory).
function ZLSexPlay.hasRope(player)
    local function isRope(item) return item and item:hasTag(ItemTag.ROPE) end
    if isRope(player:getPrimaryHandItem()) or isRope(player:getSecondaryHandItem()) then
        return true
    end
    local invItems = player:getInventory():getItems()
    for i = 0, invItems:size() - 1 do
        if isRope(invItems:get(i)) then
            return true
        end
    end
    return false
end

--- u7 (problem 9), u8: ModOption «Требовать верёвку для E-сцены» (default ON).
-- True when the option is on, the scene would newly TIE the target (it is not
-- subdued yet) and the player carries no rope. In the shipped original an E
-- scene ties the target through runZombieScene -> Subdue without ever spending
-- a rope (only the explicit "Subdue - Target" row does, via subdueWithRope), so
-- this is a design question, not a regression: hence the default keeps the
-- original behaviour and the balance decision stays with the original author.
-- The rope is required, NOT consumed: the tie stores one rope on the target
-- (_ensureRope) and the «Развязать» row hands exactly that one back.
function ZLSexPlay.sceneRopeMissing(player, zombie)
    if not getOptionValue("box_RequireRopeForScene", true) then return false end
    if player == nil or zombie == nil then return false end
    if zombie:getVariableBoolean("isSubdued") then return false end
    local md = type(zombie.getModData) == "function" and zombie:getModData() or nil
    if type(md) == "table" and md.isSubdued == true then return false end
    return not ZLSexPlay.hasRope(player)
end

--- u8 (problem 7): гейт принудительной сцены с A-Life НПС. Враждебный shell
-- refuses outright; первое связывание живого shell требует верёвку в инвентаре.
function ZLSexPlay.forcedSceneAllowed(player, zombie)
    if player == nil or zombie == nil then return false end
    local Compat = _G.ZomboLewdProjectAlife
    local isShell = Compat and type(Compat.isShell) == "function" and Compat.isShell(zombie)
    if isShell and not ZombieHandler.IsTied(zombie) then
        local stance = Compat.stanceOf and Compat.stanceOf(zombie) or nil
        if stance == "hostile" then
            player:Say(getText("IGUI_Phrase_npc_careful_sex")); return false
        end
        if not ZLSexPlay.hasRope(player) then
            if HaloTextHelper then HaloTextHelper.addBadText(player, getText("IGUI_Phrase_need_rope")) end
            return false
        end
    end
    return true
end

--- u8 (problem 6): живая сцена стартует только когда цель лежит и не встаёт —
-- иначе getup-состояние перезатирает bump и анимации на зомби нет.
local pendingDown = {}
local function whenTargetDown(player, zombie, fn)
    if pendingDown[player] then return end
    pendingDown[player] = true
    local tries = 0
    local function step()
        Events.OnTick.Remove(step)
        tries = tries + 1
        if player:isDead() or zombie:isDead() or tries > 60 then
            pendingDown[player] = nil; return
        end
        local gettingUp = type(zombie.isGettingUp) == "function" and zombie:isGettingUp()
        if zombie:isProne() and not gettingUp then
            pendingDown[player] = nil; fn(); return
        end
        pcall(zombie.setAlwaysKnockedDown, zombie, true)
        pcall(zombie.setKnockedDown, zombie, true)
        Events.OnTick.Add(step)
    end
    Events.OnTick.Add(step)
end

--- Consume one rope from the player and bind the zombie (shared by the
-- context menu and the E-key action).
-- @return true when the zombie has been subdued
function ZLSexPlay.subdueWithRope(player, zombie)
    if not player or not zombie then return false end
    if type(zombie.isDead) == "function" and zombie:isDead() then return false end
    local GuardCompat = _G.ZomboLewdProjectAlife
    if GuardCompat ~= nil and type(GuardCompat.isCorpse) == "function" and GuardCompat.isCorpse(zombie) then
        return false
    end
    local primary   = player:getPrimaryHandItem()
    local secondary = player:getSecondaryHandItem()
    local inventory = player:getInventory()
    if primary and primary:hasTag(ItemTag.ROPE) then
        primary:Use()
    elseif secondary and secondary:hasTag(ItemTag.ROPE) then
        secondary:Use()
    else
        local items = inventory:getItems()
        for i = 0, items:size() - 1 do
            local item = items:get(i)
            if item:hasTag(ItemTag.ROPE) then
                item:Use()
                break
            end
        end
    end
    player:Say(getText("IGUI_Phrase_subdued"))
    ZombieHandler.Subdue(zombie)
    return true
end

--- u4: shared zombie-scene runner (u2/u3 lifecycle). Runs after the animation
-- is picked and every refusal has passed: hold lease, subdue, dressOnce,
-- cleanup, MP scene relay. playWithZombie and playCustomWithZombie both use
-- this single lifecycle (one busy-state owner, no duplicated cleanup).
--
-- u7 (problems 6 + 7) imposes two ordering rules here:
--   * the busy latch is taken SYNCHRONOUSLY on entry (7b), before the animation
--     is queued, so a second E press cannot start a competing scene;
--   * every side effect on the TARGET (A-Life hold, Subdue -> ForceSubdue ->
--     UndressZombie, the knocked-down clear, the necro setup) runs inside the
--     Start callback (6). AnimationHandler.Play is the only owner of the order:
--     it refuses an out-of-reach target (visible refusal, no teleport) BEFORE
--     anything is applied, so a refused scene leaves the target clothed, tied
--     (if it was tied) and unfrozen (7a: the knocked-down clear now happens in
--     the same tick ISAnimationAction:start() arms the partner bump).
-- @param appearanceSnap optional snapshot of ZombieHandler.CaptureAppearance
--        (necro: taken from the body BEFORE reanimate, problem 5).
local function runZombieScene(player, targetZombie, selectedAnimation, necro, reanimatedCorpse, consensual, appearanceSnap)
    local Compat = _G.ZomboLewdProjectAlife

    local scene = {
        target   = targetZombie,
        action   = nil,
        started  = false,   -- Start ran: the target was actually touched
        relay    = false,   -- SceneStart was notified
        necroLease = false, -- NecroStart was notified
    }
    -- u7 (7b): synchronous latch. A second entry for the same player is refused
    -- before any side effect exists, so there is nothing to unwind here.
    if not latchScene(player, scene) then return false end

    -- u7 (problem 5): a necro scene must hand the body its own look back at the
    -- end. The corpse case already carries a snapshot taken before reanimate();
    -- a dead/fake-dead shell that was not reanimated gets one captured here,
    -- while it is still untouched.
    if necro and appearanceSnap == nil and type(ZombieHandler.CaptureAppearance) == "function" then
        appearanceSnap = ZombieHandler.CaptureAppearance(targetZombie)
    end

    local WornedItems       = {}
    local dressed = false
    local function dressOnce()
        if dressed then return end
        dressed = true
        if getOptionValue("box_SUndress", true) then
            ClothHandler.DressUp(player, WornedItems)
        end
    end

    --- u7 (6, 7a): the full target setup in the old pre-Play order, applied at
    -- Start so a refused scene leaves the target untouched.
    local function setupTarget()
        -- u3: lease/subdue only after ALL refusals (same leak class fixed in u2 menus).
        if not necro then
            if Compat and type(Compat.hold) == "function" then Compat.hold(targetZombie) end
            if not targetZombie:getVariableBoolean("isSubdued") then
                ZombieHandler.Subdue(targetZombie, consensual)
            end
        end

        -- Ensure the zombie is ground-level and clear any previous states.
        -- u7 (7a): same tick as the partner bump (ISAnimationAction:start()
        -- arms it right after this callback) — the zombie can no longer stand
        -- up in the window between the two.
        targetZombie:setAlwaysKnockedDown(false)
        targetZombie:setKnockedDown(false)

        if necro then
            -- Dead bodies must not look "subdued" / be killed by the animation code:
            -- the action ends with knockDown(false) and we restore the corpse state.
            targetZombie:setVariable("isSubdued", false)
            targetZombie:setVariable("MustDie", false)
            targetZombie:setVariable("AnimInProgress", false)
            targetZombie:setVariable("ZomboLewdNecroScene", true)
            local tmd = type(targetZombie.getModData) == "function" and targetZombie:getModData() or nil
            if type(tmd) == "table" then tmd.isSubdued = nil end
            pcall(targetZombie.setUseless, targetZombie, true)
            pcall(targetZombie.setFakeDead, targetZombie, false)
            -- u3: tell the server BEFORE touching a server-owned body (MP vanish fix).
            scene.necroLease = true
            notifyScene("NecroStart", { id = targetZombie:getOnlineID() })
        end

        targetZombie:update()
        targetZombie:getEmitter():stopAll()
    end

    -- Какую анимацию крутит сам зомби (нужно серверу для зеркалирования
    -- сцены остальным игрокам в мультиплеере)
    local assigned = AnimationHandler.AssignPositions({ player, targetZombie }, selectedAnimation)
    local zombiePos = assigned[targetZombie]
    local zombieAnim = zombiePos and zombiePos.stages[1].perform or "onback"

    if not necro and Compat and type(Compat.setSceneBump) == "function" then Compat.setSceneBump(targetZombie, zombieAnim) end

    local function cleanup(ply, zomb)
        unlatchScene(ply, scene)
        zomb:setVariable("AnimInProgress", false)
        if necro then
            -- u7 (problem 5): put the body's own look back BEFORE it turns into a
            -- corpse again. RestoreAppearance is the same infrastructure the
            -- save/load restore uses (sex first via setFemaleEtc, then skin/hair/
            -- body visuals/clothing visuals), so the corpse no longer keeps the
            -- random reanimate outfit nor the clothes removed for the scene.
            if appearanceSnap ~= nil and type(ZombieHandler.RestoreAppearance) == "function" then
                pcall(ZombieHandler.RestoreAppearance, zomb, appearanceSnap)
            end
            zomb:setVariable("isSubdued", false)
            zomb:setVariable("MustDie", false)
            zomb:setVariable("ZomboLewdNecroScene", false)
            local md = type(zomb.getModData) == "function" and zomb:getModData() or nil
            if type(md) == "table" then md.isSubdued = nil end
            pcall(function() zomb:getEmitter():stopAll() end)
            pcall(zomb.setUseless, zomb, true)
            pcall(zomb.setAlwaysKnockedDown, zomb, true)
            pcall(zomb.setKnockedDown, zomb, true)
            if reanimatedCorpse then
                -- Turn the temporarily reanimated body back into a corpse.
                pcall(function()
                    zomb:setFakeDead(true)
                    zomb:Kill(ply)
                end)
            else
                pcall(zomb.setFakeDead, zomb, true)
            end
            -- u7 (6): only unwind a lease that was actually requested.
            if scene.necroLease then
                notifyScene("NecroEnd", { id = zomb:getOnlineID() })
            end
            return
        end
        if not scene.started then
            -- u7 (problem 6): Play refused (out of reach / bad animation data) or
            -- the queued action died before Start. The target was never held,
            -- tied or undressed — unwinding the "scene was live" state here would
            -- itself tie or release it. Only the relay marker can exist.
            if scene.relay then
                notifyScene("SceneEnd", { kind = "zombie", targetId = zomb:getOnlineID() })
            end
            return
        end
        if Compat and type(Compat.endScene) == "function" then Compat.endScene(zomb) end
        local isShell = Compat and type(Compat.isShell) == "function" and Compat.isShell(zomb)
        local wasTied
        if Compat and type(Compat.wasTied) == "function" then
            wasTied = Compat.wasTied(zomb) == true
        else
            wasTied = zomb:getVariableBoolean("isSubdued")
        end
        if isShell and not wasTied then
            -- Свободный A-Life НПС, которого мы уложили только ради сцены:
            -- возвращаем его A-Life, иначе он навсегда остаётся связанным и
            -- стоит на месте, вместо того чтобы продолжить свою жизнь.
            ZombieHandler.Release(zomb)
        else
            -- Связанный зомби/НПС (или обычный зомби) остаётся связанным.
            -- u7: consensual is passed through so the re-tie of a CONSENTING
            -- shell no longer re-escalates reputation (it used to send the
            -- Subdue command without the flag, contradicting u6's
            -- consensual/forced split; forced re-ties keep provoking exactly
            -- as before, identically in SP and MP).
            ZombieHandler.Subdue(zomb, consensual)
        end
        -- A-Life НПС — живой человек: возвращаем одежду, снятую при Subdue.
        local md = type(zomb.getModData) == "function" and zomb:getModData() or nil
        if type(md) == "table"
                and (md.ProjectALifeOwned == true or type(md.ProjectALifeUID) == "string") then
            -- u8 (problem 10): MP — одевание авторитетно на сервере, иначе
            -- серверное зеркало возвращает одежду через ~0.5с.
            if isClient() then
                sendClientCommand(getPlayer(), ZomboLewdConfig.CommandName, "DressTarget", { id = zomb:getOnlineID() })
            else
                ClothHandler.DressUpZombie(zomb)
            end
            ZombieHandler.UpdateSubdued(zomb)
        end
        -- гасим зеркалирование сцены на сервере/у остальных клиентов
        notifyScene("SceneEnd", { kind = "zombie", targetId = zomb:getOnlineID() })
    end

    local ok = AnimationHandler.Play(
        nil,
        { player, targetZombie },
        selectedAnimation,
        true,
        true,
        {
            Update = function(action)
                if Compat and type(Compat.refresh) == "function" then Compat.refresh(targetZombie) end
                if activeSexScenes[player] then
                    activeSexScenes[player].action = action
                end
            end,
            Start = function(action)
                -- u7 (7b): the busy latch was already taken when the runner was
                -- entered; Start only marks the scene as live, which is what
                -- authorises the full teardown in cleanup().
                scene.started = true
                -- u7 (6, 7a): A-Life hold, Subdue (-> ForceSubdue, first-time
                -- undress), the knocked-down clear and the necro setup all happen
                -- here — after Play accepted the scene, in the tick that arms the
                -- partner bump. Order and side-effect sequence are unchanged.
                setupTarget()
                -- (after setupTarget on purpose: the necro block clears the flag,
                -- exactly like it used to be cleared before Start set it)
                targetZombie:setVariable("AnimInProgress", true)
                if getOptionValue("box_SUndress", true) then
                    WornedItems = ClothHandler.Undress(player)
                end
                local zOpt = getOptionValue("Cbox_ZUndress", 3)
                if zOpt and zOpt ~= 1 then
                    if necro then
                        -- u7 (problem 5b): Cbox_ZUndress only ever hit living A-Life
                        -- shells — a reanimated corpse carries none of the A-Life
                        -- modData marks, so the option was silently ignored for
                        -- necrophilia and the body stayed fully dressed. Necro
                        -- scenes honor it now; appearanceSnap re-applies the
                        -- clothing visuals when the scene ends.
                        if isClient() then
                            sendClientCommand(getPlayer(), ZomboLewdConfig.CommandName, "UndressTarget",
                                { id = targetZombie:getOnlineID(), option = zOpt })
                        else
                            ClothHandler.UndressZombie(targetZombie, zOpt)
                        end
                    else
                        -- ForceSubdue undresses only on the FIRST subdue; after we re-dress
                        -- the NPC at the end of a scene it would stay clothed next time.
                        local zmd = type(targetZombie.getModData) == "function" and targetZombie:getModData() or nil
                        if type(zmd) == "table"
                                and (zmd.ProjectALifeOwned == true or type(zmd.ProjectALifeUID) == "string") then
                            if isClient() then
                                sendClientCommand(getPlayer(), ZomboLewdConfig.CommandName, "UndressTarget",
                                    { id = targetZombie:getOnlineID(), option = zOpt })
                            else
                                ClothHandler.UndressZombie(targetZombie, zOpt)
                            end
                        end
                    end
                end
            end,
            Stop = function(action)
                dressOnce()
                cleanup(player, targetZombie)
            end,
            Perform = function(action)
                dressOnce()
                cleanup(player, targetZombie)
            end,
        }
    )

    if not ok then
        cleanup(player, targetZombie)
        return false
    end

    if not necro then
        -- Сервер ставит bump зомби авторитетно и рассылает SceneStart всем,
        -- чтобы каждый клиент отзеркалил анимацию (требование "MP: все видят")
        local sq = player:getSquare()
        scene.relay = true
        notifyScene("SceneStart", {
            kind        = "zombie",
            targetId    = targetZombie:getOnlineID(),
            consensual  = consensual == true or nil,
            animationId = selectedAnimation.id,
            durationMs  = selectedAnimation.actors and selectedAnimation.actors[1]
                and selectedAnimation.actors[1].stages and selectedAnimation.actors[1].stages[1]
                and selectedAnimation.actors[1].stages[1].duration or 30000,
            zombieAnim  = zombieAnim,
            x           = sq and sq:getX() or targetZombie:getX(),
            y           = sq and sq:getY() or targetZombie:getY(),
            z           = sq and sq:getZ() or targetZombie:getZ(),
        })
    end
    return true
end

--- u4: resolve an animation reference: an animation record (table) or an id
-- (string) looked up through AnimationUtils.
local function resolveCustomAnimation(animId)
    if type(animId) == "table" then
        if animId.id ~= nil then return animId end
        return nil
    end
    if type(animId) ~= "string" or animId == "" then return nil end
    local ok, anim = pcall(AnimationUtils.getCurrentAnimation, AnimationUtils, animId)
    if ok then return anim end
    return nil
end

--- Ensure the zombie is subdued, then play a sex scene with it.
-- Runs entirely on the client that owns the player (menu/key action are only
-- ever created for the local player). In multiplayer the subdued state is
-- re-applied through the server, everything else is a purely local animation.
-- @param player IsoPlayer
-- @param zombie IsoZombie (must be dead-on-the-ground/subdued or knocked down)
-- @param positions list of animation-position tags (defaults to ZLSexPlay.DefaultPositions)
-- @param consensual boolean dialog-consented scene (u6: no reputation escalation)
-- @return true when a scene has been started
function ZLSexPlay.playWithZombie(player, zombie, positions, necro, consensual)
    if not player or not zombie then return false end
    -- Both actors male: never start a scene, show the same-sex warning.
    if type(player.isFemale) == "function" and type(zombie.isFemale) == "function" then
        if not player:isFemale() and not zombie:isFemale() then
            player:Say(getText("IGUI_Phrase_same_sex"))
            return false
        end
    end
    local Compat = _G.ZomboLewdProjectAlife
    local isDeadBody = instanceof(zombie, "IsoDeadBody")
    local targetDead = type(zombie.isDead) == "function" and zombie:isDead()
    local alifeCorpse = Compat ~= nil and type(Compat.isCorpse) == "function" and Compat.isCorpse(zombie)
    if necro == nil then
        necro = (isDeadBody or targetDead or alifeCorpse) and true or false
    end
    if not necro and (targetDead or alifeCorpse) then
        return false
    end
    if ZLSexPlay.isBusy(player) then return false end
    if not necro and not ZLSexPlay.forcedSceneAllowed(player, zombie) then return false end

    -- A dead body (IsoDeadBody) cannot drive an animation itself: reanimate it
    -- temporarily and put it back as a corpse when the scene ends.
    local reanimatedCorpse = false
    -- u7 (problem 5a): IsoDeadBody:reanimate() builds a brand-new IsoZombie with
    -- a RANDOM look (own outfit, own sex, own skin/hair) — the body's appearance
    -- was simply lost, and the "corpse got dressed" symptom is that same random
    -- outfit. Take the shared appearance snapshot BEFORE reanimating and re-apply
    -- it to the reanimated body (setFemaleEtc runs first inside RestoreAppearance,
    -- so the model rebuild cannot wipe skin/hair/clothes afterwards). The snapshot
    -- travels to the scene runner, which re-applies it when the body is turned
    -- back into a corpse — so the look survives the whole scene.
    -- ZombieHandler.RestoreInventory is deliberately NOT used: it is additive
    -- (inv:AddItem per stored type) and would duplicate the loot the reanimated
    -- body already carries. That is the known "item dupes on restore" limitation.
    local appearanceSnap = nil
    if isDeadBody then
        if not necro then return false end
        if type(zombie.isAnimal) == "function" and zombie:isAnimal() then return false end
        if type(ZombieHandler.CaptureAppearance) == "function" then
            appearanceSnap = ZombieHandler.CaptureAppearance(zombie)
        end
        local srcBody = zombie
        local okR, reanimated = pcall(zombie.reanimate, zombie)
        if not okR or not reanimated then return false end
        zombie = reanimated
        -- u8 (problem 5): reanimate() создаёт новый инвентарь — переносим лут
        -- исходного трупа, иначе тело пустое. Оба аксессора guarded: если их
        -- нет, перенос молча пропускается (best-effort, см. Known limitations).
        local srcInv = (type(srcBody.getInventory) == "function" and srcBody:getInventory())
            or (type(srcBody.getContainer) == "function" and srcBody:getContainer()) or nil
        local dstInv = zombie:getInventory()
        if srcInv and dstInv and type(srcInv.getItems) == "function" then
            local items = srcInv:getItems()
            for i = items:size() - 1, 0, -1 do
                local it = items:get(i)
                if it then srcInv:Remove(it); dstInv:AddItem(it) end
            end
        end
        reanimatedCorpse = true
        -- A freshly reanimated corpse starts as an on-floor "reanimated player"
        -- zombie; that state takes priority over the bump animation and calls
        -- setBumpType("") on exit, so only the player would animate. Clear the
        -- reanimation/floor flags so the bump pose can actually play.
        local function callMethod(obj, method, ...)
            if type(obj[method]) == "function" then
                pcall(obj[method], obj, ...)
            end
        end
        callMethod(zombie, "setOnFloor", false)
        callMethod(zombie, "setReanimate", false)
        callMethod(zombie, "setReanimateTimer", 0)
        callMethod(zombie, "setCrawler", false)
        callMethod(zombie, "setCanWalk", true)
        callMethod(zombie, "setFallOnFront", false)
        callMethod(zombie, "setReanimatedPlayer", false)
        callMethod(zombie, "setWasFakeDead", false)
        callMethod(zombie, "setBumpDone", false)
        callMethod(zombie, "setBumpFall", false)
        callMethod(zombie, "setBumpStaggered", false)
        if type(zombie.clearVariable) == "function" then
            pcall(zombie.clearVariable, zombie, "ReanimateAnim")
            pcall(zombie.clearVariable, zombie, "BumpAnimFinished")
        end
        if appearanceSnap ~= nil and type(ZombieHandler.RestoreAppearance) == "function" then
            pcall(ZombieHandler.RestoreAppearance, zombie, appearanceSnap)
        end
    end
    if not zombie or (type(zombie.isDead) == "function" and zombie:isDead()) then return false end

    local targetZombie = zombie

    local requesterFemale = player:isFemale()
    local targetFemale    = targetZombie:isFemale()
    local maleCount, femaleCount
    if requesterFemale and targetFemale then
        maleCount, femaleCount = 0, 2
        -- Female/female scenes only support the slow ("Consent") animation.
        positions = { "Consent" }
    else
        -- F/M and M/F configs have one male and one female actor.
        maleCount, femaleCount = 1, 1
    end

    local tags
    if necro then
        -- Necrophilia picks a random animation by the gender pair tag only:
        -- NecroF2F / NecroF2M / NecroM2F (no position submenu / position tag).
        if requesterFemale and targetFemale then
            tags = { "NecroF2F" }
        elseif requesterFemale and not targetFemale then
            tags = { "NecroF2M" }
        else
            tags = { "NecroM2F" }
        end
    else
        positions = positions or DefaultPositions
        local sPosition = positions[ZombRand(1, #positions + 1)]
        tags = { sPosition }
        if requesterFemale and targetFemale then
            tags[#tags + 1] = "f2f"
        end
    end

    local availableAnimations = AnimationUtils:getAnimations(2, maleCount, femaleCount, tags)
    if not availableAnimations or #availableAnimations == 0 then
        return false
    end
    local randomIndex       = ZombRand(1, #availableAnimations + 1)
    local selectedAnimation = availableAnimations[randomIndex]
    if not selectedAnimation then return false end
    if necro then
        return runZombieScene(player, targetZombie, selectedAnimation, necro, reanimatedCorpse, consensual, appearanceSnap)
    end
    whenTargetDown(player, targetZombie, function()
        runZombieScene(player, targetZombie, selectedAnimation, false, false, consensual, nil)
    end)
    return true
end

--- u4: custom-animation zombie scene (merged from ZLRapeZombie). Same lifecycle
-- as playWithZombie: busy state, hold lease, dressOnce and cleanup; the animation
-- is supplied explicitly (id string or animation record) instead of picked from
-- a position tag.
-- @param player IsoPlayer
-- @param zombie IsoZombie living/subdued target (corpses are refused here)
-- @param animId animation id (string) or animation record (table)
-- @return true when a scene has been started
function ZLSexPlay.playCustomWithZombie(player, zombie, animId)
    if not player or not zombie then return false end
    if instanceof(zombie, "IsoDeadBody") then return false end
    if type(player.isFemale) == "function" and type(zombie.isFemale) == "function" then
        if not player:isFemale() and not zombie:isFemale() then
            player:Say(getText("IGUI_Phrase_same_sex"))
            return false
        end
    end
    local Compat = _G.ZomboLewdProjectAlife
    local targetDead = type(zombie.isDead) == "function" and zombie:isDead()
    local alifeCorpse = Compat ~= nil and type(Compat.isCorpse) == "function" and Compat.isCorpse(zombie)
    if targetDead or alifeCorpse then return false end
    if ZLSexPlay.isBusy(player) then return false end
    if not ZLSexPlay.forcedSceneAllowed(player, zombie) then return false end
    local selectedAnimation = resolveCustomAnimation(animId)
    if selectedAnimation == nil then return false end
    whenTargetDown(player, zombie, function()
        runZombieScene(player, zombie, selectedAnimation, false, false)
    end)
    return true
end

--- u10: MP player-player сцена. Синхронный busy-латч (один владелец), общий
-- origin из серверного relay, барьер Ready/Go, cleanup не пишет чужому актёру.
function ZLSexPlay.playWithRemote(me, partner, animationId, sceneArgs)
    if not me or not partner or me == partner then return false end
    local scene = {
        target = partner, action = nil, started = false, endedByServer = false,
        key = sceneArgs and sceneArgs.key
            or (sceneArgs and ZLCompat.sceneKey(sceneArgs.p1Id, sceneArgs.p2Id))
            or ZLCompat.sceneKey(me:getOnlineID(), partner:getOnlineID()),
    }
    if ZLSexPlay.isBusy(me) then
        -- сервер уже выделил слот — честно сообщаем отказ, а не молчим
        notifyScene("SceneEnd", { kind = "player", key = scene.key,
            p1Id = sceneArgs and sceneArgs.p1Id or me:getOnlineID(),
            p2Id = sceneArgs and sceneArgs.p2Id or partner:getOnlineID(),
            aborted = true })
        return false
    end
    if not latchScene(me, scene) then return false end   -- СИНХРОННО, до очереди

    local animationData = AnimationUtils:getCurrentAnimation(animationId)
    if not animationData then
        unlatchScene(me, scene)
        notifyScene("SceneEnd", { kind = "player", key = scene.key,
            p1Id = sceneArgs and sceneArgs.p1Id or me:getOnlineID(),
            p2Id = sceneArgs and sceneArgs.p2Id or partner:getOnlineID(),
            aborted = true })
        return false
    end

    local WornedItems = {}
    local dressed = false
    local function dressOnce()
        if dressed then return end
        dressed = true
        if getOptionValue("box_SUndress", true) then
            ClothHandler.DressUp(me, WornedItems)
        end
    end

    local function cleanup(p, silent, aborted)
        unlatchScene(p, scene)
        p:setVariable("AnimInProgress", false)
        -- u10: запись BumpDone партнёра УБРАНА — чужой актёр не наш.
        -- Сброс bump придёт серверным SceneEnd.
        if not silent and not scene.endedByServer then
            notifyScene("SceneEnd", {
                kind = "player", key = scene.key,
                p1Id = sceneArgs and sceneArgs.p1Id or me:getOnlineID(),
                p2Id = sceneArgs and sceneArgs.p2Id or partner:getOnlineID(),
                p1Name = sceneArgs and sceneArgs.p1Name or me:getUsername(),
                p2Name = sceneArgs and sceneArgs.p2Name or partner:getUsername(),
                aborted = aborted or nil,
            })
        end
    end

    -- u10: общий origin/направление из серверного relay (одна точка на всех экранах)
    local sceneSync
    if type(sceneArgs) == "table" and type(sceneArgs.originX) == "number" then
        sceneSync = { x = sceneArgs.originX, y = sceneArgs.originY, z = sceneArgs.originZ,
            faceDx = sceneArgs.faceDx, faceDy = sceneArgs.faceDy }
    end

    local acts = AnimationHandler.Play(
        nil,
        { me, partner },
        animationData,
        true,   -- u10: disableCancel=true (паритет с зомби-сценами; отмена через abort)
        true,
        {
            Update = function(action)
                if activeSexScenes[me] == scene then scene.action = action end
            end,
            Start = function(action)
                scene.started = true
                me:setVariable("AnimInProgress", true)
                if getOptionValue("box_SUndress", true) then
                    WornedItems = ClothHandler.Undress(me)
                end
            end,
            Stop = function(action)
                dressOnce()
                cleanup(me, false, true)
            end,
            Perform = function(action)
                dressOnce()
                cleanup(me, false, false)
            end,
        },
        true, -- visualOther
        sceneSync
    )

    if not acts or not acts[1] then
        cleanup(me, false, true)
        return false
    end
    local action = acts[1]
    action.holdUntilGo = true
    -- ленивый require: ZLMultiplayer требует ZLSexPlay на этапе загрузки
    local MP = require("ZomboLewd/ZLMultiplayer")
    MP.awaitGo(scene.key, action)
    sendClientCommand(getPlayer(), ZomboLewdConfig.CommandName, "SceneReady", { key = scene.key })
    return true
end

--- u10: конец сцены, пришедший с сервера — гасим свою половину тихо.
function ZLSexPlay.endByKey(key)
    if not key then return end
    for p, sc in pairs(activeSexScenes) do
        if sc.key == key then
            sc.endedByServer = true
            if sc.action then sc.action:forceStop() else unlatchScene(p, sc) end
            return
        end
    end
end

return ZLSexPlay
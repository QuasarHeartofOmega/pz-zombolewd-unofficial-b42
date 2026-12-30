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

-- u2: single busy-state owner. The context menu used to keep its own table.
function ZLSexPlay.markBusy(player, scene) activeSexScenes[player] = scene end
function ZLSexPlay.clearBusy(player)       activeSexScenes[player] = nil   end

--- Stop an ongoing sex scene for a player (used by other modules/tests).
function ZLSexPlay.abort(player)
    local scene = activeSexScenes[player]
    if scene and scene.action then
        scene.action:forceStop()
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
local function runZombieScene(player, targetZombie, selectedAnimation, necro, reanimatedCorpse, consensual)
    local Compat = _G.ZomboLewdProjectAlife
    -- u3: lease/subdue only after ALL refusals (same leak class fixed in u2 menus).
    if not necro then
        if Compat and type(Compat.hold) == "function" then Compat.hold(targetZombie) end
        if not targetZombie:getVariableBoolean("isSubdued") then
            ZombieHandler.Subdue(targetZombie, consensual)
        end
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

    -- Ensure the zombie is ground-level and clear any previous states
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
        notifyScene("NecroStart", { id = targetZombie:getOnlineID() })
    end

    targetZombie:update()
    targetZombie:getEmitter():stopAll()

    local scene = {
        target   = targetZombie,
        action   = nil,
    }

    -- Какую анимацию крутит сам зомби (нужно серверу для зеркалирования
    -- сцены остальным игрокам в мультиплеере)
    local assigned = AnimationHandler.AssignPositions({ player, targetZombie }, selectedAnimation)
    local zombiePos = assigned[targetZombie]
    local zombieAnim = zombiePos and zombiePos.stages[1].perform or "onback"

    if not necro and Compat and type(Compat.setSceneBump) == "function" then Compat.setSceneBump(targetZombie, zombieAnim) end

    local function cleanup(ply, zomb)
        activeSexScenes[ply] = nil
        zomb:setVariable("AnimInProgress", false)
        if necro then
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
            notifyScene("NecroEnd", { id = zomb:getOnlineID() })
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
            ClothHandler.DressUpZombie(zomb)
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
                activeSexScenes[player] = scene
                targetZombie:setVariable("AnimInProgress", true)
                if getOptionValue("box_SUndress", true) then
                    WornedItems = ClothHandler.Undress(player)
                end
                -- ForceSubdue undresses only on the FIRST subdue; after we re-dress
                -- the NPC at the end of a scene it would stay clothed next time.
                if not necro then
                    local zOpt = getOptionValue("Cbox_ZUndress", 3)
                    if zOpt and zOpt ~= 1 then
                        local zmd = type(targetZombie.getModData) == "function" and targetZombie:getModData() or nil
                        if type(zmd) == "table"
                                and (zmd.ProjectALifeOwned == true or type(zmd.ProjectALifeUID) == "string") then
                            ClothHandler.UndressZombie(targetZombie, zOpt)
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

    -- A dead body (IsoDeadBody) cannot drive an animation itself: reanimate it
    -- temporarily and put it back as a corpse when the scene ends.
    local reanimatedCorpse = false
    if isDeadBody then
        if not necro then return false end
        if type(zombie.isAnimal) == "function" and zombie:isAnimal() then return false end
        local okR, reanimated = pcall(zombie.reanimate, zombie)
        if not okR or not reanimated then return false end
        zombie = reanimated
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
    return runZombieScene(player, targetZombie, selectedAnimation, necro, reanimatedCorpse, consensual)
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
    local selectedAnimation = resolveCustomAnimation(animId)
    if selectedAnimation == nil then return false end
    return runZombieScene(player, zombie, selectedAnimation, false, false)
end

--- Start a mutual player-player scene on THIS client.
-- Runs from a "SceneStart" relay received from the server: both participants
-- start the same animation simultaneously, each driving their own character
-- through a timed action while the remote half is rendered via a bump.
function ZLSexPlay.playWithRemote(me, partner, animationId)
    if not me or not partner or me == partner then return false end
    if ZLSexPlay.isBusy(me) then return false end

    local animationData = AnimationUtils:getCurrentAnimation(animationId)
    if not animationData then return false end

    local WornedItems = {}
    local dressed = false
    local function dressOnce()
        if dressed then return end
        dressed = true
        if getOptionValue("box_SUndress", true) then
            ClothHandler.DressUp(me, WornedItems)
        end
    end

    local function cleanup(p)
        activeSexScenes[p] = nil
        p:setVariable("AnimInProgress", false)
        -- сбросить bump-подсветку удалённого партнёра
        partner:setVariable("BumpDone", true)
        -- пусть сервер объявит конец сцены, чтобы зрители сбросили зеркало
        notifyScene("SceneEnd", {
            kind = "player",
            p1Id = me:getOnlineID(),
            p2Id = partner:getOnlineID(),
            p1Name = me:getUsername(),
            p2Name = partner:getUsername(),
        })
    end

    local ok = AnimationHandler.Play(
        nil,
        { me, partner },
        animationData,
        false,
        true,
        {
            Update = function(action)
                if activeSexScenes[me] then
                    activeSexScenes[me].action = action
                end
            end,
            Start = function(action)
                activeSexScenes[me] = { target = partner, action = action }
                me:setVariable("AnimInProgress", true)
                if getOptionValue("box_SUndress", true) then
                    WornedItems = ClothHandler.Undress(me)
                end
            end,
            Stop = function(action)
                dressOnce()
                cleanup(me)
            end,
            Perform = function(action)
                dressOnce()
                cleanup(me)
            end,
        },
        true -- visualOther: партнёр только рендерится (bump), движется им сам его клиент
    )

    if not ok then
        cleanup(me)
        return false
    end
    return true
end

return ZLSexPlay
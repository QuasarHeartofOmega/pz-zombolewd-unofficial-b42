---@diagnostic disable: unnecessary-if
--- Multiplayer scene manager (client side).
-- Responsibilities:
--  1. Mirror sex scenes received from the server so other players see them
--     (zombie scenes: bump mirror; player-player scenes: participants play
--     their own half, viewers mirror both actors).
--  2. Consent flow: show a yes/no prompt for incoming proposals and forward the
--     accept/decline decision to the server.
local ZLSexPlay        = require("ZomboLewd/ZLSexPlay")
local AnimationUtils   = require("ZomboLewd/Animation/ZomboLewdAnimationUtils")
local AnimationHandler = require("ZomboLewd/Animation/ZomboLewdAnimationHandler")
local ZombieHandler    = require("ZomboLewd/ZomboLewdZombieHandler")

local ZLMultiplayer = {}

--- Find a player object (local or remote) by its online id.
function ZLMultiplayer.findPlayerByOnlineId(id)
    if not id then return nil end
    local me = getPlayer()
    if me and me:getOnlineID() == id then return me end
    local players = getOnlinePlayers()
    if players then
        for i = 0, players:size() - 1 do
            local p = players:get(i)
            if p and p:getOnlineID() == id then return p end
        end
    end
    return nil
end

--- Find a player object (local or remote) by username.
function ZLMultiplayer.findPlayerByUsername(name)
    if not name or name == "" then return nil end
    local me = getPlayer()
    if me and me:getUsername() == name then return me end

    -- getPlayerFromUsername возвращает живой объект игрока (клиента и сервера)
    local known = getPlayerFromUsername(name)
    if known then return known end

    local players = getOnlinePlayers()
    if players then
        for i = 0, players:size() - 1 do
            local p = players:get(i)
            if p and p:getUsername() == name then return p end
        end
    end
    return nil
end

--- True if the given character is a real remote player in multiplayer.
function ZLMultiplayer.isRemotePlayer(obj)
    if not obj then return false end
    if not instanceof(obj, "IsoPlayer") then return false end
    -- u9: B42 IsoAnimal derives from IsoPlayer — a companion dog is NOT a player.
    if type(obj.isAnimal) == "function" and obj:isAnimal() then return false end
    if obj == getPlayer() then return false end
    if not (isClient() or isServer()) then return false end
    -- u9: ownership from the engine, not getUsername() (lags on join) and not split-screen indices. Local co-op still works: isLocalPlayer() is true.
    if type(obj.isLocalPlayer) == "function" then
        if obj:isLocalPlayer() then return false end
    else
        for i = 0, 3 do
            local p = getSpecificPlayer(i)
            if p and p == obj then return false end
        end
    end
    local okId, id = pcall(obj.getOnlineID, obj)
    if not okId or type(id) ~= "number" or id < 0 then return false end
    return true
end

--------------------------------------------------------------------------------
-- Consent request flow (client -> server)
--------------------------------------------------------------------------------

--- Entry from the context menu: propose sex to a remote player.
function ZLMultiplayer.requestSex(me, target, animationId, positionKey)
    if not me or not target or not animationId then return false end
    if not isClient() then return false end
    if not ZLMultiplayer.isRemotePlayer(target) then return false end

    sendClientCommand(getPlayer(), ZomboLewdConfig.CommandName, "AskSex", {
        targetId    = target:getOnlineID(),
        targetName  = target:getUsername(),
        animationId = animationId,
        positionKey = positionKey or "ContextMenu_AskForSex_Consent",
    })
    me:Say(getText("IGUI_Phrase_sex_request"))
    return true
end

--- Send the accept/decline decision of the prompted player.
function ZLMultiplayer.acceptSex(args)
    if not (args and args.requesterId and args.animationId) then return end
    sendClientCommand(getPlayer(), ZomboLewdConfig.CommandName, "AcceptSex", {
        requesterId = args.requesterId,
        animationId = args.animationId,
    })
end

function ZLMultiplayer.declineSex(args)
    if not (args and args.requesterId) then return end
    sendClientCommand(getPlayer(), ZomboLewdConfig.CommandName, "DeclineSex", {
        requesterId = args.requesterId,
    })
end

--------------------------------------------------------------------------------
-- Incoming commands from the server (server -> client)
--------------------------------------------------------------------------------

--- Show a yes/no consent dialog for an incoming proposal.
function ZLMultiplayer.showSexAsk(args)
    if not isClient() or not args then return end
    -- u3: an expired prompt must be swept even if .prompt leaked non-nil,
    -- otherwise every later proposal is auto-declined for the whole session.
    if ZLMultiplayer.promptDeadlineMs and getTimestampMs() >= ZLMultiplayer.promptDeadlineMs then
        local old = ZLMultiplayer.promptArgs
        ZLMultiplayer._dismissPrompt()
        if old then ZLMultiplayer.declineSex(old) end
    end
    -- u2: a second proposal used to overwrite .prompt and leak the first modal.
    if ZLMultiplayer.prompt then
        ZLMultiplayer.declineSex(args)
        return
    end
    if ZLSexPlay.isBusy(getPlayer()) then
        ZLMultiplayer.declineSex(args)
        return
    end

    local text = getText("IGUI_SexAsk_Text", args.requesterName or "?", getText(args.positionKey or "ContextMenu_AskForSex_Consent"))
    if not text or text == "" then text = (args.requesterName or "?") .. " proposes. Accept?" end
    local modal = ISModalDialog:new(
        0, 0, 320, 160,
        text,
        true,
        { args = args },
        function(target, button)
            ZLMultiplayer._dismissPrompt()
            if button.internal == "YES" then
                ZLMultiplayer.acceptSex(target.args)
            else
                ZLMultiplayer.declineSex(target.args)
            end
        end,
        0
    )
    modal:initialise()
    modal:addToUIManager()

    ZLMultiplayer.prompt          = modal
    ZLMultiplayer.promptArgs      = args
    ZLMultiplayer.promptDeadlineMs = getTimestampMs() + 30000
end

--- Dismiss the current consent dialog (after a click or an automatic timeout).
function ZLMultiplayer._dismissPrompt()
    local prompt = ZLMultiplayer.prompt
    ZLMultiplayer.prompt          = nil
    ZLMultiplayer.promptArgs      = nil
    ZLMultiplayer.promptDeadlineMs = nil
    if prompt then
        pcall(function()
            if prompt:getIsVisible() then prompt:destroy() end
        end)
    end
end

--- Notify the requesting player that their proposal was declined.
function ZLMultiplayer.onSexDeclined(args)
    if not isClient() then return end
    local me = getPlayer()
    if me and (args and args.requesterId) then
        me:Say(getText("IGUI_Phrase_sex_declined"))
    end
end

--------------------------------------------------------------------------------
-- Scene mirroring (server -> client)
--------------------------------------------------------------------------------

local pendingScene   = nil
local pendingSceneAt = 0
local lastRetryMs    = 0

--- Start playing (or mirroring) a scene announced by the server.
function ZLMultiplayer.onSceneStart(args)
    if not isClient() or not args then return end

    if (args.kind or "") == "zombie" then
        local zombie = ZombieHandler.FindByOnlineId(args.targetId)
        if zombie and not zombie:isDead() then
            -- инициатор сам крутит сцену локально; зрители лишь зеркалят bump.
            -- Bump-состояние зомби авторитетно держит сервер.
            if not zombie:getVariableBoolean("AnimInProgress") and args.zombieAnim then
                zombie:setBumpType(args.zombieAnim)
            end
        end
    elseif (args.kind or "") == "player" then
        ZLMultiplayer._startPlayerScene(args)
    end
end

--- Stop mirroring after the server ended a scene.
function ZLMultiplayer.onSceneEnd(args)
    if not isClient() or not args then return end
    if (args.kind or "") == "player" then
        for _, name in ipairs({ args.p1Name, args.p2Name }) do
            local p = ZLMultiplayer.findPlayerByUsername(name)
            if p then p:setVariable("BumpDone", true) end
        end
        return
    end
    if (args.kind or "") ~= "zombie" then return end
    local zombie = ZombieHandler.FindByOnlineId(args.targetId)
    if zombie and not zombie:getVariableBoolean("AnimInProgress") then
        zombie:setVariable("BumpDone", true)
    end
end

--- Player-player scene: participants each play their own half, viewers mirror.
function ZLMultiplayer._startPlayerScene(args)
    local me = getPlayer()
    if not me or not args.animationId then return end

    local localId = me:getOnlineID()
    local isRequester = args.p1Id and args.p1Id == localId
    local isPartner   = args.p2Id and args.p2Id == localId

    if isRequester or isPartner then
        -- u8 (problem 11): username can lag behind on join — resolve by onlineId too.
        local partner = isRequester
            and (ZLMultiplayer.findPlayerByUsername(args.p2Name) or ZLMultiplayer.findPlayerByOnlineId(args.p2Id))
            or (ZLMultiplayer.findPlayerByUsername(args.p1Name) or ZLMultiplayer.findPlayerByOnlineId(args.p1Id))
        if partner then
            pendingScene = nil
            ZLSexPlay.playWithRemote(me, partner, args.animationId)
        else
            -- партнёр ещё не загрузился рядом — пробуем позже
            pendingScene   = args
            pendingSceneAt = getTimestampMs()
        end
        return
    end

    -- зритель: просто зеркалим bump обоих участников
    local p1 = ZLMultiplayer.findPlayerByUsername(args.p1Name)
    local p2 = ZLMultiplayer.findPlayerByUsername(args.p2Name)
    if p1 and p2 then
        pendingScene = nil
        AnimationHandler.PlayVisual({ p1, p2 }, AnimationUtils:getCurrentAnimation(args.animationId))
    end
end

--------------------------------------------------------------------------------
-- Per-frame housekeeping: consent dialog timeout + pending-scene retry
--------------------------------------------------------------------------------

local function onUpdate()
    -- u3: sweep by deadline alone; do not require .prompt to be non-nil.
    if ZLMultiplayer.promptDeadlineMs
        and getTimestampMs() >= ZLMultiplayer.promptDeadlineMs
    then
        local args = ZLMultiplayer.promptArgs
        ZLMultiplayer._dismissPrompt()
        -- не отвечено вовремя — считаем отказом
        if args then ZLMultiplayer.declineSex(args) end
    end

    if pendingScene then
        local now = getTimestampMs()
        if now - lastRetryMs < 250 then return end
        lastRetryMs = now
        if now - pendingSceneAt > 8000 then
            DebugLog.log("[ZomboLewd] pending player scene dropped after 8s: partner object not resolvable")
            pendingScene = nil
            return
        end
        ZLMultiplayer._startPlayerScene(pendingScene)
    end
end

Events.OnPlayerUpdate.Add(onUpdate)

Events.OnPlayerDeath.Add(function(p)
    if p == getPlayer() then ZLMultiplayer._dismissPrompt() end
end)

return ZLMultiplayer
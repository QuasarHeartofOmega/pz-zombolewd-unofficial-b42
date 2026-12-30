---@diagnostic disable: unnecessary-if
---@diagnostic disable: assign-type-mismatch
--- Quick actions on the vanilla "Interact" key (E by default):
-- * standing next to an already bound (subdued) zombie  -> have sex with it
-- * standing next to a lying / knocked-down zombie (and carrying a rope) -> bind it
-- The quick action only triggers when a valid target is in reach, otherwise the
-- key keeps its normal game behaviour (opening doors, harvesting, ...).
local ZLSexPlay = require("ZomboLewd/ZLSexPlay")

local KeyHandler = {}

local lastTriggerMs = 0
local TRIGGER_COOLDOWN_MS = 500

local function isBindable(zombie)
    return zombie:isProne() or zombie:isKnockedDown() or zombie:isCrawling() or zombie:isUseless()
end

--- Collect zombies on the square the player stands on or the 8 neighbours,
-- return the closest one.
local function findNearbyZombie(player)
    local sq = player:getSquare()
    if not sq then return nil end
    local px, py, pz = sq:getX(), sq:getY(), sq:getZ()

    local best, bestDist = nil, 99999
    local function consider(z)
        if not z or z:isDead() then return end
        local Compat = _G.ZomboLewdProjectAlife
        if Compat ~= nil and type(Compat.isCorpse) == "function" and Compat.isCorpse(z) then return end
        if z:getVariableBoolean("AnimInProgress") then return end
        local d = math.abs(z:getX() - px) + math.abs(z:getY() - py)
        if d < bestDist then
            bestDist = d
            best = z
        end
    end

    for dx = -1, 1 do
        for dy = -1, 1 do
            local s = getCell():getGridSquare(px + dx, py + dy, pz)
            if s then
                consider(s:getZombie())
                local mobiles = s:getMovingObjects()
                if mobiles then
                    for i = 0, mobiles:size() - 1 do
                        local o = mobiles:get(i)
                        if instanceof(o, "IsoZombie") then
                            consider(o)
                        end
                    end
                end
            end
        end
    end
    return best
end

local function ZLonKeyPressed(key)
    if not getCore():isKey("Interact", key) then return end

    local player = getSpecificPlayer(0)
    -- Аккуратно: все "ранние выходы" собраны в одном месте
    if not player or player:isDead() or player:getVehicle() or player:isAsleep()
            or ZLSexPlay.isBusy(player) or isPlayerDoingActionThatCanBeCancelled(player) then
        return
    end

    local now = getTimestampMs()
    if now - lastTriggerMs < TRIGGER_COOLDOWN_MS then return end

    local zombie = findNearbyZombie(player)
    if not zombie or zombie:isDead() then return end
    local GuardCompat = _G.ZomboLewdProjectAlife
    if GuardCompat ~= nil and type(GuardCompat.isCorpse) == "function" and GuardCompat.isCorpse(zombie) then return end

    local Compat = _G.ZomboLewdProjectAlife
    local isNpc = Compat ~= nil and type(Compat.isShell) == "function" and Compat.isShell(zombie)

    local function refuseSameSex()
        if not player:isFemale() and not zombie:isFemale() then
            HaloTextHelper.addBadText(player, getText("IGUI_Phrase_same_sex"))
            return true
        end
        return false
    end

    -- u7 (problem 9, design option, default OFF): the original lets an E scene tie
    -- a living NPC without ever spending a rope (the rope is only consumed by the
    -- explicit "Subdue - Target" row / the isBindable branch below). With the
    -- ModOption on, an E scene that would newly TIE the target now needs a rope in
    -- the inventory — the refusal is visible instead of silent. The rope is
    -- required, not consumed: the tie stores one on the target and «Развязать»
    -- gives it back. Balance stays the original author's call, hence default off.
    local function refuseNeedRope()
        if ZLSexPlay.sceneRopeMissing(player, zombie) then
            HaloTextHelper.addBadText(player, getText("IGUI_Phrase_need_rope"))
            return true
        end
        return false
    end

    if isNpc then
        if refuseSameSex() then return end
        if refuseNeedRope() then return end
        -- NPC из Project A-Life: не связываем, а занимаемся с ним сексом
        lastTriggerMs = now
        GameKeyboard.eatKeyPress(key)
        ZLSexPlay.playWithZombie(player, zombie)
    elseif zombie:getVariableBoolean("isSubdued") then
        if refuseSameSex() then return end
        -- Связанный зомби -> секс с ним
        lastTriggerMs = now
        GameKeyboard.eatKeyPress(key)
        ZLSexPlay.playWithZombie(player, zombie)
    elseif isBindable(zombie) then
        -- Лежащий зомби -> связывание (нужна верёвка)
        if not ZLSexPlay.hasRope(player) then return end
        lastTriggerMs = now
        GameKeyboard.eatKeyPress(key)
        ZLSexPlay.subdueWithRope(player, zombie)
    end
end

Events.OnKeyPressed.Add(ZLonKeyPressed)

return KeyHandler

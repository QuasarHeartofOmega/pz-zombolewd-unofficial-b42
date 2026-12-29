---@diagnostic disable: unnecessary-if
--- Shared helper: repair damage on a corpse (IsoDeadBody) or a living/subdued
-- zombie (IsoZombie) without reanimating or releasing it.
-- Clears blood, dirt, holes, wound/bandage overlays from the body visual, cleans
-- wounds/bleeding in BodyDamage, cleans worn clothing and inventory item
-- visuals/condition, and invalidates the corpse atlas / resets the model so the
-- change is rendered. The corpse stays a corpse, the zombie stays as it was.
local CorpseRepair = {}

local function call(obj, method, ...)
    if obj == nil or type(obj[method]) ~= "function" then return nil end
    local ok, res = pcall(obj[method], obj, ...)
    if ok then return res end
    return nil
end

local function maxBloodParts()
    if type(BloodBodyPartType) == "table" and BloodBodyPartType.MAX ~= nil then
        local ok, n = pcall(function() return BloodBodyPartType.MAX:index() end)
        if ok and type(n) == "number" then return n end
    end
    return 0
end

--- True for body overlay visuals that represent wounds/damage/bandages.
local function isDamageVisual(iv)
    if iv == nil then return false end
    local itemType = call(iv, "getItemType")
    if type(itemType) == "string" then
        if itemType:find("ZedDmg_", 1, true) or itemType:find("Bandage_", 1, true)
                or itemType:find("Wound_", 1, true) then
            return true
        end
    end
    local script = call(iv, "getScriptItem")
    if script then
        local cat = call(script, "getDisplayCategory")
        if cat == "ZedDmg" or cat == "Bandage" or cat == "Wound" then return true end
    end
    return false
end

--- Clean blood/dirt/holes/patches on an ItemVisual and its InventoryItem.
local function repairItemVisual(iv, item, maxParts)
    if iv == nil then return end
    call(iv, "removeBlood")
    call(iv, "removeDirt")
    for i = 0, maxParts - 1 do
        call(iv, "removeHole", i)
        call(iv, "removePatch", i)
    end
    if item ~= nil then
        local maxCond = call(item, "getConditionMax")
        if type(maxCond) == "number" and maxCond > 0 then
            call(item, "setCondition", maxCond, true)
        end
        call(item, "setBloodLevel", 0)
        call(item, "synchWithVisual")
    end
end

local function repairItems(container, maxParts, seen)
    if container == nil then return end
    local items = call(container, "getItems")
    if not items then return end
    for i = 0, items:size() - 1 do
        local item = items:get(i)
        if item ~= nil and not seen[item] then
            seen[item] = true
            repairItemVisual(call(item, "getVisual"), item, maxParts)
        end
    end
end

local function repairWorn(body, maxParts, seen)
    local worn = call(body, "getWornItems")
    if worn == nil then return end
    local list = call(worn, "getItems")
    if list then
        for i = 0, list:size() - 1 do
            local wi = list:get(i)
            local item = wi and call(wi, "getItem") or nil
            if item ~= nil and not seen[item] then
                seen[item] = true
                repairItemVisual(call(item, "getVisual"), item, maxParts)
            end
        end
    end
    -- Worn visuals exposed through IsoDeadBody:getItemVisuals
    if ItemVisuals ~= nil and type(ItemVisuals.new) == "function" then
        local ok, ivs = pcall(function()
            local list = ItemVisuals.new()
            body:getItemVisuals(list)
            return list
        end)
        if ok and ivs then
            for i = 0, ivs:size() - 1 do
                local iv = ivs:get(i)
                local item = iv and call(iv, "getInventoryItem") or nil
                if item ~= nil then
                    if not seen[item] then
                        seen[item] = true
                        repairItemVisual(iv, item, maxParts)
                    end
                else
                    repairItemVisual(iv, nil, maxParts)
                end
            end
        end
    end
    -- Living zombies draw clothing from their own itemVisuals list rather than
    -- wornItems; clean every entry directly (idempotent). IsoDeadBody only has
    -- the getItemVisuals(ItemVisuals) overload (handled above), so skip it here
    -- to avoid calling it with 0 arguments (Kahlua logs an error even in pcall).
    local isDeadBody = type(instanceof) == "function" and instanceof(body, "IsoDeadBody")
    local direct = (not isDeadBody) and call(body, "getItemVisuals") or nil
    if direct ~= nil and type(direct.size) == "function" then
        local okS, size = pcall(direct.size, direct)
        if okS and type(size) == "number" then
            for i = 0, size - 1 do
                local iv = direct:get(i)
                local item = iv and call(iv, "getInventoryItem") or nil
                repairItemVisual(iv, item, maxParts)
                if item ~= nil then seen[item] = true end
            end
        end
    end
end

--- Clear wounds, bleeding, bandages and blood state in BodyDamage (zombies /
-- alive characters only; IsoDeadBody has no usable BodyDamage and call() skips it).
local function repairWounds(body)
    local bd = call(body, "getBodyDamage")
    if bd == nil then return false end
    local restored = false
    if type(bd.RestoreToFullHealth) == "function" then
        local ok = pcall(bd.RestoreToFullHealth, bd)
        if ok then restored = true end
    end
    if not restored then
        -- Fallback: restore each body part individually.
        local parts = call(bd, "getBodyParts")
        if parts ~= nil and type(parts.size) == "function" then
            local okS, size = pcall(parts.size, parts)
            if okS and type(size) == "number" then
                for i = 0, size - 1 do
                    local part = parts:get(i)
                    if part ~= nil and type(part.RestoreToFullHealth) == "function" then
                        pcall(part.RestoreToFullHealth, part)
                        restored = true
                    end
                end
            end
        end
    end
    return restored
end

local function repairHumanVisual(body, maxParts)
    local hv = call(body, "getHumanVisual")
    if hv == nil then return false end

    -- Snapshot appearance (clear() wipes skin/hair/outfit/rot stage as well).
    local snap = {
        skinColor       = call(hv, "getSkinColor"),
        skinIdx         = call(hv, "getSkinTextureIndex"),
        skinName        = call(hv, "getSkinTexture"),
        hairColor       = call(hv, "getHairColor"),
        beardColor      = call(hv, "getBeardColor"),
        natHairColor    = call(hv, "getNaturalHairColor"),
        natBeardColor   = call(hv, "getNaturalBeardColor"),
        hairModel       = call(hv, "getHairModel"),
        beardModel      = call(hv, "getBeardModel"),
        bodyHair        = call(hv, "getBodyHairIndex"),
        outfit          = call(hv, "getOutfit"),
        nonAttachedHair = call(hv, "getNonAttachedHair"),
    }
    local rotStage
    pcall(function() rotStage = hv.zombieRotStage end)

    -- Keep non-damage body overlays (hair stubble, mod genitals, etc.).
    local keepVisuals = {}
    local bodyVisuals = call(hv, "getBodyVisuals")
    if bodyVisuals then
        for i = 0, bodyVisuals:size() - 1 do
            local iv = bodyVisuals:get(i)
            if iv ~= nil and not isDamageVisual(iv) then
                keepVisuals[#keepVisuals + 1] = iv
            end
        end
    end

    call(hv, "clear")

    if snap.skinColor then call(hv, "setSkinColor", snap.skinColor) end
    if type(snap.skinIdx) == "number" then call(hv, "setSkinTextureIndex", snap.skinIdx) end
    if type(snap.skinName) == "string" and snap.skinName ~= "" then
        call(hv, "setSkinTextureName", snap.skinName)
    end
    if snap.hairColor then call(hv, "setHairColor", snap.hairColor) end
    if snap.beardColor then call(hv, "setBeardColor", snap.beardColor) end
    if snap.natHairColor then call(hv, "setNaturalHairColor", snap.natHairColor) end
    if snap.natBeardColor then call(hv, "setNaturalBeardColor", snap.natBeardColor) end
    if type(snap.hairModel) == "string" then call(hv, "setHairModel", snap.hairModel) end
    if type(snap.beardModel) == "string" then call(hv, "setBeardModel", snap.beardModel) end
    if type(snap.bodyHair) == "number" then call(hv, "setBodyHairIndex", snap.bodyHair) end
    if snap.outfit then call(hv, "setOutfit", snap.outfit) end
    if type(snap.nonAttachedHair) == "string" then
        call(hv, "setNonAttachedHair", snap.nonAttachedHair)
    end
    if type(rotStage) == "number" then
        pcall(function() hv.zombieRotStage = rotStage end)
    end

    local newBodyVisuals = call(hv, "getBodyVisuals")
    if newBodyVisuals then
        for _, iv in ipairs(keepVisuals) do
            pcall(newBodyVisuals.add, newBodyVisuals, iv)
        end
    end
    return true
end

--- Repair damage on a corpse (IsoDeadBody) or a living/subdued zombie
-- (IsoZombie) and keep it in its current state (no reanimation / no release).
-- @param body IsoDeadBody|IsoZombie
-- @return boolean true when something was repaired
function CorpseRepair.repair(body)
    if body == nil then return false end
    if type(body.isAnimal) == "function" and body:isAnimal() then return false end

    local maxParts = maxBloodParts()
    repairHumanVisual(body, maxParts)
    repairWounds(body)

    local seen = {}
    repairWorn(body, maxParts, seen)
    repairItems(call(body, "getInventory"), maxParts, seen)
    repairItems(call(body, "getContainer"), maxParts, seen)

    call(body, "invalidateCorpse")
    call(body, "setInvalidateNextRender", true)
    call(body, "resetModelNextFrame")
    return true
end

--- Repair damage on a zombie (IsoZombie) without reanimating or releasing it.
-- Same cleaning as CorpseRepair.repair; provided as an explicit alias.
function CorpseRepair.repairZombie(zombie)
    return CorpseRepair.repair(zombie)
end

return CorpseRepair

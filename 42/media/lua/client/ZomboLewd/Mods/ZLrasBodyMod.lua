---@diagnostic disable: unnecessary-if, unresolved-require
-- Compatibility hack between ZomboLewd's dynamic genital system
-- (client/ZomboLewd/ZlPenisHandler.lua) and ra's Body Mod (SP-only).
--
-- rasBodyMod renders its own male private part as a worn body item at the
-- custom body location "rasbomo:maleprivatepart" (managed by
-- ManageBodyShared/RasBodyModManageBodyIG.lua). ZomboLewd renders a second,
-- independent penis as a dynamic ItemVisual. Without coordination both can be
-- visible at the same time.
--
-- Desired behaviour:
--   * outside sex scenes: show rasBodyMod's penis, hide ZomboLewd's;
--   * during sex scenes:  show ZomboLewd's penis, hide rasBodyMod's.
--
-- Zombies/NPCs are not managed by rasBodyMod, so they always keep ZomboLewd's
-- penis (old behaviour).

if not getActivatedMods():contains("rasBodyMod") then return end
if _G.ZLrasBodyModHackLoaded then return end
_G.ZLrasBodyModHackLoaded = true

local ZomboLewd    = require("ZomboLewd/ZomboLewd")
local ActionEvents = ZomboLewd.AnimationHandler.ActionEvents

local MALE_PRIVATE_PART   = "rasbomo:maleprivatepart"
local privatePartLocation = ItemBodyLocation.get(ResourceLocation.of(MALE_PRIVATE_PART))

-- Characters currently inside a ZomboLewd scene. Set/cleared by the animation
-- action events; this is the authoritative source for the hack (the per-actor
-- modData flags are written a little later than the undress callback).
local sceneActors = {}

local function isInScene(character)
    if character == nil then return false end
    if sceneActors[character] then return true end
    local ok, v = pcall(character.getVariableBoolean, character, "AnimInProgress")
    return ok and v == true
end

-- True for characters whose body is managed by rasBodyMod (players). Zombies /
-- NPCs are untouched by the mod, so they keep ZomboLewd's penis everywhere.
local function isRasBodyCharacter(character)
    if character == nil then return false end
    local ok, zombie = pcall(character.isZombie, character)
    return ok and zombie == false
end

-- ZomboLewd's penis visibility (see ZomboLewdPenisVisibleOverride in
-- ZlPenisHandler.lua). While rasBodyMod is installed, ZomboLewd's penis only
-- shows inside a scene, where it is the animated one.
function ZomboLewdPenisVisibleOverride(character, exposed)
    if not isRasBodyCharacter(character) then
        return exposed
    end
    return isInScene(character) and exposed
end

-- rasBodyMod's private part ---------------------------------------------------
-- Take it off while a scene plays and make rasBodyMod rebuild it afterwards
-- (PenisType == "None" forces ManageMalePrivatePart to re-equip the item).
local function hideRasPrivatePart(player)
    local data = player:getModData().RasBodyMod
    if type(data) == "table" then
        data.PenisType = "None"
    end
    if not privatePartLocation then return end
    local item = player:getWornItem(privatePartLocation)
    if item then
        player:setWornItem(privatePartLocation, nil)
        if player.resetModelNextFrame then player:resetModelNextFrame() end
    end
end

-- Stop rasBodyMod from putting the private part back on during a scene: wrap
-- its queue builder so it emits a "remove" command instead of a re-equip.
local okBody, manageBody = pcall(require, "ManageBodyShared/RasBodyModManageBodyIG")
if okBody and type(manageBody) == "table"
        and type(manageBody.ManageMalePrivatePart) == "function"
        and not manageBody.zomboLewdWrapped then
    manageBody.zomboLewdWrapped = true
    local baseManageMalePrivatePart = manageBody.ManageMalePrivatePart
    function manageBody.ManageMalePrivatePart(player, args, equipQueue)
        if isInScene(player) then
            if type(equipQueue) == "table" then
                table.insert(equipQueue, {
                    actionName = "EquipBodyItem",
                    args = { bodyLocation = MALE_PRIVATE_PART, itemID = nil },
                })
            else
                hideRasPrivatePart(player)
            end
            return
        end
        return baseManageMalePrivatePart(player, args, equipQueue)
    end
elseif not okBody then
    DebugLog.log("[Zombolewd] rasBodyMod hack: ManageBody module not available")
end

-- Scene lifecycle -------------------------------------------------------------
local function refreshPenis(character)
    if type(ZomboLewdPenisClothingUpdated) == "function" then
        ZomboLewdPenisClothingUpdated(character)
    end
end

local function onSceneChanged(action, active)
    local function handle(character)
        if character == nil then return end
        sceneActors[character] = active or nil
        if isRasBodyCharacter(character) then
            if active then
                hideRasPrivatePart(character)
            else
                -- Let rasBodyMod restore its item; PenisType was reset to "None"
                -- so ManageMalePrivatePart rebuilds it.
                triggerEvent("OnClothingUpdated", character)
            end
        end
        refreshPenis(character)
    end

    handle(action.character)
    for _, other in ipairs(action.otherActions or {}) do
        handle(other.character)
    end
end

table.insert(ActionEvents.Start,   function(action) onSceneChanged(action, true)  end)
table.insert(ActionEvents.Stop,    function(action) onSceneChanged(action, false) end)
table.insert(ActionEvents.Perform, function(action) onSceneChanged(action, false) end)

DebugLog.log("[Zombolewd] rasBodyMod compatibility hack loaded")

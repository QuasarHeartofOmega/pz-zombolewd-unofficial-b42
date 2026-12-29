---@diagnostic disable: unnecessary-if
-- Context menu module: necrophilia with corpses (requires the Necrophiliac trait).
-- Works both with IsoDeadBody corpses and with dead / fake-dead IsoZombie bodies.
-- The menu is a single option "Use corpse": it launches a random animation whose
-- tag matches the player/corpse gender pair (NecroF2F / NecroF2M / NecroM2F).
local ZLSexPlay = require("ZomboLewd/ZLSexPlay")

local function onNecroCorpse(worldObjects, character, corpse)
    DebugLog.log("[ZomboLewd] /ZLNecroCorpse.lua/onNecroCorpse")
    if not character:isFemale() and not corpse:isFemale() then
        character:Say(getText("IGUI_Phrase_same_sex"))
        return
    end
    ZLSexPlay.playWithZombie(character, corpse, nil, true)
end

--- Main export: build the context menu for a corpse target.
return function(ContextMenuClass, character, corpse, context, worldObjects)
    DebugLog.log("[ZomboLewd] ZLNecroCorpse function")
    if corpse == nil or character == nil then return end
    if not character:hasTrait(ZombolewdRegistries.Necrophiliac) then return end
    if instanceof(corpse, "IsoDeadBody")
            and type(corpse.isAnimal) == "function" and corpse:isAnimal() then
        return
    end

    local opts = PZAPI.ModOptions:getOptions("ZomboLewdFramework")
    if opts and opts:getOption("box_Survivor_Sex")
            and not opts:getOption("box_Survivor_Sex"):getValue() then
        return
    end

    -- Same-sex pair: do not build the option. Never Say() while the context
    -- menu is being built: right-clicking a corpse must stay silent so the
    -- vanilla grab/drag corpse action is not interrupted by a refusal phrase.
    if not character:isFemale() and not corpse:isFemale() then
        return
    end
    context:addOption(getText("ContextMenu_Necro_corpse"), worldObjects, onNecroCorpse, character, corpse)
end

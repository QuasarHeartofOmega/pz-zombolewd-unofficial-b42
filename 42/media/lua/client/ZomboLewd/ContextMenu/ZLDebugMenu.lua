-- External dependencies
local PZAPI        = PZAPI
local ISContextMenu  = ISContextMenu
local ISToolTip      = ISToolTip

-- Game classes
local IsoPlayer       = IsoPlayer
local IsoZombie       = IsoZombie

-- Module configuration
local ZomboLewdConfig = ZomboLewdConfig

-- Localization
local getText         = getText

-- ===== Action Dispatchers =====
-- u6: the MP spawn commands had no server handlers (client sends were a no-op).
-- Spawn only where the modules actually run: singleplayer or on the server.

--- Execute the "SpawnIsoZombieSurvivor" action
local function spawnIsoZombieSurvivor(worldObjs, player)
    if isServer() then
        ZomboLewdConfig.Modules.SpawnIsoZombieSurvivor(worldObjs, player)
    else
        print("Debug spawn available only in singleplayer or on server")
    end
end

--- Execute the "SpawnIsoPlayerSurvivor" action
local function spawnIsoPlayerSurvivor(worldObjs, player)
    if isServer() then
        ZomboLewdConfig.Modules.SpawnIsoPlayerSurvivor(worldObjs, player)
    else
        print("Debug spawn available only in singleplayer or on server")
    end
end

--- Execute the "SpawnIsoSurvivor" action
local function spawnIsoSurvivor(worldObjs, player)
    if isServer() then
        ZomboLewdConfig.Modules.SpawnIsoSurvivor(worldObjs, player)
    else
        print("Debug spawn available only in singleplayer or on server")
    end
end

--- Execute the "spawnZombie" action
local function spawnZombie(worldObjs, player)
    if isServer() then
        ZomboLewdConfig.Modules.SpawnZombie(worldObjs, player)
    else
        print("Debug spawn available only in singleplayer or on server")
    end
end

-- ===== Context Menu Builder =====

--- Builds the debug submenu under the world-object context menu
-- Triggers only if the "box_debug" option is enabled
return function(contextMenuAPI, player, context, worldObjs)
    local options = PZAPI.ModOptions:getOptions("ZomboLewdFramework")
    if not options:getOption("box_debug"):getValue() then
        return
    end

    -- Main debug menu entry
    local mainOpt  = context:addOption(getText("ContextMenu_Debug_Option"), worldObjs)
    local subMenu  = ISContextMenu:getNew(context)
    context:addSubMenu(mainOpt, subMenu)

    -- Helper to add a submenu entry with tooltip
    local function addDebugOption(textKey, tooltipKey, callback)
        local tip = ISToolTip:new()
        tip.description = getText(tooltipKey)
        tip:initialise()
        tip:setVisible(false)

        local opt = subMenu:addOption(getText(textKey), worldObjs, callback, player)
        opt.toolTip = tip
    end

    addDebugOption(
        "ContextMenu_Debug_Spawn_IsoZombie_Survivor",
        "ContextMenu_Debug_Spawn_IsoZombie_Survivor_Description",
        spawnIsoZombieSurvivor
    )
    addDebugOption(
        "ContextMenu_Debug_Spawn_IsoPlayer_Survivor",
        "ContextMenu_Debug_Spawn_IsoPlayer_Survivor_Description",
        spawnIsoPlayerSurvivor
    )
    addDebugOption(
        "ContextMenu_Debug_Spawn_IsoSurvivor",
        "ContextMenu_Debug_Spawn_IsoSurvivor_Description",
        spawnIsoSurvivor
    )
    addDebugOption(
        "ContextMenu_Debug_Spawn_Zombie",
        "ContextMenu_Debug_Spawn_Zombie_Description",
        spawnZombie
    )       
end

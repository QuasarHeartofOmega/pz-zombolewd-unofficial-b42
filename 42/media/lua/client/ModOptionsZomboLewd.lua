require "ZomboLewd/ZomboLewdConfig"
ZomboLewdConfig = ZomboLewdConfig or {
	keyBind   = nil,
	checkBox  = nil,
	textEntry = nil,
	multiBox  = nil,
	comboBox  = nil,
	colorPick = nil,
	slider    = nil,
	button    = nil    
}

local function ZomboLewdModOptions() 
	local options = PZAPI.ModOptions:create("ZomboLewdFramework", "Project ZomboLewd Options")
	options:addSeparator()
	options:addTitle("IGUI_Zl_Main_Part")
	--options:addDescription(getText("Project ZomboLewd Options"))
    ZomboLewdConfig.checkBox = options:addTickBox("box_Survivor_Sex", getText("IGUI_Ask_Survivor_Sex"), true, getText("IGUI_Ask_Survivor_Sex_TT"))
    ZomboLewdConfig.checkBox = options:addTickBox("box_debug", getText("IGUI_Debug_Mode"), false, getText("IGUI_Debug_Mode_TT"))
    options:addTitle("IGUI_Zl_Sex_Part")
    ZomboLewdConfig.checkBox = options:addTickBox("box_SUndress", getText("IGUI_SUndress"), true, getText("IGUI_SUndress_TT"))
	ZomboLewdConfig.comboBox= options:addComboBox("Cbox_ZUndress",getText("IGUI_ZUndress"))
	ZomboLewdConfig.comboBox:addItem(getText("IGUI_ZUndress_opt1"),false)
	ZomboLewdConfig.comboBox:addItem(getText("IGUI_ZUndress_opt2"),false)
	ZomboLewdConfig.comboBox:addItem(getText("IGUI_ZUndress_opt3"),true)
    -- u7 (problem 9, design option, DEFAULT OFF): the original lets the quick "E"
    -- scene tie a living NPC for free (the rope is only spent by "Subdue - Target").
    -- Not a regression, so the shipped behaviour stays untouched unless the player
    -- opts in. When on, an E scene that would newly tie the target requires a rope
    -- in the inventory (required, not consumed — the tie stores one on the target
    -- and "Untie" hands that one back).
    ZomboLewdConfig.checkBox = options:addTickBox("box_RequireRopeForScene", getText("IGUI_RequireRopeForScene"), false, getText("IGUI_RequireRopeForScene_TT"))
    ZomboLewdConfig.checkBox = options:addTickBox("box_SCureZ", getText("IGUI_SCure_Zombification"), true, getText("IGUI_SCure_Zombification_TT"))
    ZomboLewdConfig.checkBox = options:addTickBox("box_SFitness", getText("IGUI_Sex_fitness"), true, getText("IGUI_Sex_fitness_TT"))
	options:addTitle("IGUI_Zl_Stats_Part")
	-- Decrease of stress / panic / unhappiness per animation tick
	-- (ApplyBasicTraits.lua ActionEvents.Update).
	ZomboLewdConfig.slider = options:addSlider("slider_StressDecrease", getText("IGUI_StressDecrease"), 0, 0.02, 0.001, 0.002, getText("IGUI_StressDecrease_TT"))
	ZomboLewdConfig.slider = options:addSlider("slider_PanicDecrease", getText("IGUI_PanicDecrease"), 0, 0.05, 0.001, 0.005, getText("IGUI_PanicDecrease_TT"))
	ZomboLewdConfig.slider = options:addSlider("slider_UnhappinessDecrease", getText("IGUI_UnhappinessDecrease"), 0, 20, 0.5, 2, getText("IGUI_UnhappinessDecrease_TT"))
	options:addSeparator()
end

ZomboLewdModOptions()

-- ApplyBasicTraits lives in Animation/Effects/ and is not referenced anywhere else,
-- so make sure it is loaded (idempotent: the file has its own double-load guard).
require("ZomboLewd/Animation/Effects/ApplyBasicTraits")
-- Same for the cum-decal cleaning hooks.
require("ZomboLewd/ZomboLewdCumCleanup")
-- And the "restore corpses and zombies" context-menu action.
require("ZomboLewd/ContextMenu/ZLRestoreState")

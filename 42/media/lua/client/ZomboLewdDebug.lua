---@diagnostic disable: call-non-callable, unnecessary-if
local ZomboLewdModOptions = PZAPI.ModOptions:getOptions("ZomboLewdFramework")

DebugLog.log("[Zombolewd] debug options No Event:")
print("box_Survivor_Sex = ", ZomboLewdModOptions:getOption("box_Survivor_Sex"):getValue())
print("box_debug = ", ZomboLewdModOptions:getOption("box_debug"):getValue())
print("box_SUndress = ", ZomboLewdModOptions:getOption("box_SUndress"):getValue())
print("Cbox_ZUndress = ", ZomboLewdModOptions:getOption("Cbox_ZUndress"):getValue())
print("box_SCureZ = ", ZomboLewdModOptions:getOption("box_SCureZ"):getValue())
print("box_SFitness = ", ZomboLewdModOptions:getOption("box_SFitness"):getValue())
DebugLog.log("registries (custom traits):")
DebugLog.log(string.format("ZombolewdRegistries.Succuby: %s", tostring(ZombolewdRegistries.Succuby)))

Events.OnGameStart.Add(function (player)
	DebugLog.log("[Zombolewd] debug options OnGameStart:")
	print("box_Survivor_Sex = ", ZomboLewdModOptions:getOption("box_Survivor_Sex"):getValue())
    print("box_debug = ", ZomboLewdModOptions:getOption("box_debug"):getValue())
	print("box_SUndress = ", ZomboLewdModOptions:getOption("box_SUndress"):getValue())
	print("Cbox_ZUndress = ", ZomboLewdModOptions:getOption("Cbox_ZUndress"):getValue())
	print("box_SCureZ = ", ZomboLewdModOptions:getOption("box_SCureZ"):getValue())
	print("box_SFitness = ", ZomboLewdModOptions:getOption("box_SFitness"):getValue())
	DebugLog.log("Clear AnimLog.txt file...")
	-- Build 42 removed getModFileWriter; getFileWriter(filename, createIfNull, append)
	-- writes into the game's Lua cache directory (same place AnimLog.txt used to be).
	local AnimfFile = getFileWriter("AnimLog.txt", true, false)
	if AnimfFile then
		AnimfFile:write("Current ssesion anim:\n")
		AnimfFile:close()
	end
	--local bodyDamage = player:getBodyDamage()
	--print("Player InfectionLevel = ", bodyDamage:getInfectionLevel())
	DebugLog.log("[Zombolewd] mods loaded:")
	local act_mods = getActivatedMods()
	if act_mods then
		for mod_order = 0, act_mods:size()-1 do		
            DebugLog.log(string.format("Mod order %d . %s", mod_order,act_mods:get(mod_order)))
        end
	else
		DebugLog.log("No loaded mod detected")
	end
end)


---@diagnostic disable: unnecessary-if
--- Context-menu action: restore the state of nearby corpses and zombies.
-- Costs 0.5 L of water (clean or tainted) combined across fluid containers
-- in the player's hands and inventory. Restores zombies that were subdued / fake-dead /
-- animated by the mod and repairs damage on dead bodies while keeping them corpses.
if _G.ZomboLewdRestoreStateLoaded then return end
_G.ZomboLewdRestoreStateLoaded = true

local ZombieHandler = require("ZomboLewd/ZomboLewdZombieHandler")
local ClothHandler  = require("ZomboLewd/ZomboLewdClothHandler")
local CorpseRepair  = require("ZomboLewd/ZomboLewdCorpseRepair")

local WATER_COST = 0.5

local function getContainer()
	local ok, cfg = pcall(require, "ZomboLewd/ZomboLewdConfig")
	if ok and type(cfg) == "table" and cfg.CommandName then return cfg end
	if type(ZomboLewdConfig) == "table" then return ZomboLewdConfig end
	return { CommandName = "ZomboLewd" }
end

local function isWaterContainer(fc)
	if fc == nil then return false end
	if type(fc.contains) ~= "function" or type(fc.getAmount) ~= "function" then return false end
	if fc:getAmount() <= 0 then return false end
	return (type(Fluid) == "table" and (
		(Fluid.Water ~= nil and fc:contains(Fluid.Water)) or
		(Fluid.TaintedWater ~= nil and fc:contains(Fluid.TaintedWater))))
		or false
end

--- Collect every water container item (hands first, then inventory, no duplicates).
local function findWaterItems(player)
	local items, seen = {}, {}
	local function add(item)
		if item == nil or seen[item] then return end
		local fc = type(item.getFluidContainer) == "function" and item:getFluidContainer() or nil
		if isWaterContainer(fc) then
			seen[item] = true
			items[#items + 1] = item
		end
	end
	add(player:getPrimaryHandItem())
	add(player:getSecondaryHandItem())
	local inv = player:getInventory()
	if inv then
		local list = type(inv.getItems) == "function" and inv:getItems() or nil
		if list then
			for i = 0, list:size() - 1 do add(list:get(i)) end
		elseif type(inv.containsEvalRecurse) == "function" then
			inv:containsEvalRecurse(function(it) add(it); return false end)
		end
	end
	return items
end

--- Total water available across all collected containers.
local function totalWater(items)
	local total = 0
	for _, item in ipairs(items) do
		local fc = type(item.getFluidContainer) == "function" and item:getFluidContainer() or nil
		if isWaterContainer(fc) then total = total + fc:getAmount() end
	end
	return total
end

--- Drain WATER_COST litres of water across the containers (hand-first order).
local function consumeWater(items)
	local need = WATER_COST
	for _, item in ipairs(items) do
		if need <= 0.0001 then break end
		local fc = type(item.getFluidContainer) == "function" and item:getFluidContainer() or nil
		if isWaterContainer(fc) then
			local amount = fc:getAmount()
			if amount <= need + 0.0001 then
				fc:removeFluid()
				need = need - amount
			else
				if type(fc.removeFluid) == "function" then
					pcall(fc.removeFluid, fc, need)
				else
					fc:adjustAmount(amount - need)
				end
				need = 0
			end
		end
	end
	return need <= 0.0001
end

local function isAnimalCorpse(body)
	return type(body.isAnimal) == "function" and body:isAnimal()
end

local function isDeadZombieOrigin(z)
	if type(z.isDead) == "function" and z:isDead() then return true end
	if type(z.isFakeDead) == "function" and z:isFakeDead() then return true end
	if type(z.isForceFakeDead) == "function" and z:isForceFakeDead() then return true end
	local Compat = _G.ZomboLewdProjectAlife
	if Compat ~= nil and type(Compat.isCorpse) == "function" and Compat.isCorpse(z) then
		return true
	end
	return false
end

--- Collect zombies on the clicked square (and neighbours) and corpses near it.
local function collectTargets(square, player)
	local targets = { zombies = {}, bodies = {} }
	if not square then return targets end
	local seenZ, seenB = {}, {}
	local origin = square
	local function addSquare(sq, checkCorpses)
		if not sq then return end
		local z = sq:getZombie()
		if instanceof(z, "IsoZombie") and not seenZ[z] then
			seenZ[z] = true
			targets.zombies[#targets.zombies + 1] = z
		end
		local mobiles = sq:getMovingObjects()
		if mobiles then
			for i = 0, mobiles:size() - 1 do
				local o = mobiles:get(i)
				if instanceof(o, "IsoZombie") and not seenZ[o] then
					seenZ[o] = true
					targets.zombies[#targets.zombies + 1] = o
				end
			end
		end
		if checkCorpses then
			local function addBody(b)
				if b and instanceof(b, "IsoDeadBody") and not isAnimalCorpse(b) and not seenB[b] then
					seenB[b] = true
					targets.bodies[#targets.bodies + 1] = b
				end
			end
			addBody(sq:getDeadBody())
			local deadList = sq:getDeadBodys()
			if deadList then
				for i = 0, deadList:size() - 1 do addBody(deadList:get(i)) end
			end
			local static = sq:getStaticMovingObjects()
			if static then
				for i = 0, static:size() - 1 do
					local o = static:get(i)
					if instanceof(o, "IsoDeadBody") then addBody(o) end
				end
			end
		end
	end
	addSquare(origin, true)
	local x, y, z = origin:getX(), origin:getY(), origin:getZ()
	for dx = -1, 1 do
		for dy = -1, 1 do
			if dx ~= 0 or dy ~= 0 then
				addSquare(getCell():getGridSquare(x + dx, y + dy, z), false)
			end
		end
	end
	return targets
end

local function isTiedZombie(z)
	if type(z.getVariableBoolean) == "function" then
		local ok, v = pcall(z.getVariableBoolean, z, "isSubdued")
		if ok and v then return true end
	end
	local md = type(z.getModData) == "function" and z:getModData() or nil
	return type(md) == "table" and md.isSubdued == true
end

local function repairZombieDamage(z)
	if CorpseRepair and type(CorpseRepair.repair) == "function" then
		pcall(CorpseRepair.repair, z)
	elseif CorpseRepair and type(CorpseRepair.repairZombie) == "function" then
		pcall(CorpseRepair.repairZombie, z)
	end
	if type(z.resetModelNextFrame) == "function" then pcall(z.resetModelNextFrame, z) end
end

local function restoreZombieLocal(z)
	local Compat = _G.ZomboLewdProjectAlife
	local tied = isTiedZombie(z)
	if tied then
		-- Tied (subdued) zombie: keep it tied — do NOT ForceRelease, do NOT
		-- clear isSubdued/rope/marker, do NOT release A-Life hold / re-dress.
		-- Only cancel pending death/animation flags and clean wounds/blood.
		pcall(function()
			z:setVariable("MustDie", false)
			z:setVariable("AnimInProgress", false)
		end)
		if type(z.setForceFakeDead) == "function" then pcall(z.setForceFakeDead, z, false) end
		if type(z.setFakeDead) == "function" then pcall(z.setFakeDead, z, false) end
		if type(z.setUseless) == "function" then pcall(z.setUseless, z, true) end
		if type(z.setAlwaysKnockedDown) == "function" then pcall(z.setAlwaysKnockedDown, z, true) end
		if type(z.setKnockedDown) == "function" then pcall(z.setKnockedDown, z, true) end
		if type(z.setBumpType) == "function" then pcall(z.setBumpType, z, "onback") end
		if Compat and type(Compat.keepDown) == "function" then pcall(Compat.keepDown, z) end
		if type(ZombieHandler.ZlPutRope) == "function" then pcall(ZombieHandler.ZlPutRope, z) end
		pcall(function()
			z:getEmitter():stopAll()
			if type(z.getPathFindBehavior2) == "function" and z:getPathFindBehavior2() then
				z:getPathFindBehavior2():cancel()
			end
			if type(z.setPath2) == "function" then z:setPath2(nil) end
		end)
		repairZombieDamage(z)
		return
	end

	pcall(ZombieHandler.ForceRelease, z)
	pcall(function()
		z:setVariable("MustDie", false)
		z:setVariable("AnimInProgress", false)
		z:setVariable("isSubdued", false)
	end)
	local md = type(z.getModData) == "function" and z:getModData() or nil
	if type(md) == "table" then
		md.isSubdued = nil
		md.zomboLewdSubdueAt = nil
	end
	if type(z.setForceFakeDead) == "function" then pcall(z.setForceFakeDead, z, false) end
	if type(z.setFakeDead) == "function" then pcall(z.setFakeDead, z, false) end
	if type(z.setUseless) == "function" then pcall(z.setUseless, z, false) end
	if type(z.setAlwaysKnockedDown) == "function" then pcall(z.setAlwaysKnockedDown, z, false) end
	if type(z.knockDown) == "function" then pcall(z.knockDown, z, false) end
	pcall(function() z:getEmitter():stopAll() end)
	if Compat and type(Compat.release) == "function" then pcall(Compat.release, z) end
	pcall(ClothHandler.DressUpZombie, z)
	repairZombieDamage(z)
end

local function restoreBody(body)
	if body == nil then return end
	-- Repair corpse damage (blood, dirt, holes, wounds, worn clothing) while
	-- keeping the body a corpse — never reanimate it.
	CorpseRepair.repair(body)
end

local function onRestoreState(worldObjects, player, targets)
	if not player or player:isDead() then return end
	local waterItems = findWaterItems(player)
	if totalWater(waterItems) < WATER_COST - 0.0001 or not consumeWater(waterItems) then
		if HaloTextHelper and HaloTextHelper.addBadText then
			HaloTextHelper.addBadText(player, getText("IGUI_RestoreState_NoWater"))
		end
		return
	end

	local cfg = getContainer()
	if isClient() then
		for _, z in ipairs(targets.zombies) do
			if type(z.getOnlineID) == "function" then
				sendClientCommand(player, cfg.CommandName, "RestoreState", { id = z:getOnlineID() })
			end
		end
		for _, b in ipairs(targets.bodies) do
			local sq = b:getSquare()
			if sq then
				sendClientCommand(player, cfg.CommandName, "RestoreCorpse", { x = sq:getX(), y = sq:getY(), z = sq:getZ() })
			end
		end
	else
		for _, z in ipairs(targets.zombies) do restoreZombieLocal(z) end
		for _, b in ipairs(targets.bodies) do restoreBody(b) end
	end

	if HaloTextHelper and HaloTextHelper.addGoodText then
		HaloTextHelper.addGoodText(player, getText("IGUI_RestoreState_Done"))
	end
end

local function onFillWorldObjectContextMenu(playerIndex, context, worldObjects, test)
	if test then return end
	local player = getSpecificPlayer(playerIndex)
	if not player or player:isDead() or player:getVehicle() or player:isAsleep() then return end

	-- Determine the clicked square: cursor corpse pick, or the object's square.
	local square = nil
	local picker = IsoObjectPicker and IsoObjectPicker.Instance
	if picker and type(picker.PickCorpse) == "function" then
		local ok, picked = pcall(picker.PickCorpse, picker, getMouseX(), getMouseY())
		if ok and picked and type(picked.getSquare) == "function" then square = picked:getSquare() end
	end
	if not square then
		for _, raw in ipairs(worldObjects or {}) do
			local obj = raw
			if type(raw) == "table" then
				obj = raw.object or raw.square or raw
			end
			if obj then
				if instanceof(obj, "IsoGridSquare") then
					square = obj
					break
				elseif type(obj.getSquare) == "function" and obj:getSquare() then
					square = obj:getSquare()
					break
				end
			end
		end
	end
	if not square then square = player:getSquare() end
	if not square then return end

	local targets = collectTargets(square, player)
	if #targets.zombies == 0 and #targets.bodies == 0 then return end

	context:addOption(getText("ContextMenu_RestoreState"), worldObjects, onRestoreState, player, targets)
end

Events.OnFillWorldObjectContextMenu.Add(onFillWorldObjectContextMenu)

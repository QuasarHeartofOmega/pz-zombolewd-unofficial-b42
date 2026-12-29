---@diagnostic disable: unnecessary-if
-- Make ZomboLewd's cum floor decals cleanable with the vanilla bleach/mop
-- action, exactly like blood.
--
-- The decals are plain tile objects, so the vanilla ISCleanBlood action does not
-- touch them. We tag them in Cum.lua (modData.zomboLewdCum) and:
--   * let ISWorldObjectContextMenu.canCleanBlood() accept squares that only have
--     cum, as long as the player carries a cleaning liquid + a stain cleaner;
--   * remove the cum objects when ISCleanBlood completes.

if _G.ZomboLewdCumCleanupLoaded then return end
_G.ZomboLewdCumCleanupLoaded = true

local CUM_SPRITES = {
	["cum_floor_large_01"] = true,
	["cum_floor_large_02"] = true,
	["cum_floor_large_03"] = true,
}

local function spriteName(obj)
	if obj == nil or type(obj.getSprite) ~= "function" then return nil end
	local ok, sprite = pcall(obj.getSprite, obj)
	if not ok or sprite == nil then return nil end
	if type(sprite.getName) ~= "function" then return nil end
	local ok2, name = pcall(sprite.getName, sprite)
	if ok2 then return name end
	return nil
end

local function isCumObject(obj)
	if obj == nil then return false end
	if type(obj.hasModData) == "function" and obj:hasModData() then
		local ok, md = pcall(obj.getModData, obj)
		if ok and type(md) == "table" and md.zomboLewdCum == true then return true end
	end
	local name = spriteName(obj)
	if name ~= nil and CUM_SPRITES[name] then return true end
	if type(obj.getTile) == "function" then
		local ok, tile = pcall(obj.getTile, obj)
		if ok and CUM_SPRITES[tile] then return true end
	end
	return false
end

local function forEachObject(square, callback)
	if square == nil or type(square.getObjects) ~= "function" then return end
	local ok, objects = pcall(square.getObjects, square)
	if not ok or objects == nil or type(objects.size) ~= "function" then return end
	for i = objects:size() - 1, 0, -1 do
		callback(objects:get(i))
	end
end

function ZomboLewdSquareHasCum(square)
	local found = false
	forEachObject(square, function(obj)
		if not found and isCumObject(obj) then found = true end
	end)
	return found
end

function ZomboLewdRemoveCumFromSquare(square)
	local toRemove = {}
	forEachObject(square, function(obj)
		if isCumObject(obj) then toRemove[#toRemove + 1] = obj end
	end)
	for _, obj in ipairs(toRemove) do
		local removed = false
		if type(square.RemoveTileObject) == "function" then
			removed = pcall(square.RemoveTileObject, square, obj)
		end
		if not removed and type(square.transmitRemoveItemFromSquare) == "function" then
			pcall(square.transmitRemoveItemFromSquare, square, obj)
		end
	end
end

local function hasCleaningSupplies(playerObj)
	if playerObj == nil then return false end
	local inv = playerObj:getInventory()
	if inv == nil then return false end

	local bleach = inv:containsEvalRecurse(function(item)
		local fc = item:getFluidContainer()
		return fc ~= nil
			and (fc:contains(Fluid.Bleach) or fc:contains(Fluid.CleaningLiquid))
			and fc:getAmount() >= ZomboidGlobals.CleanBloodBleachAmount
	end)
	local cleaner = inv:containsTagEvalRecurse(ItemTag.CLEAN_STAINS, function(item)
		return not item:isBroken()
	end)
	return bleach and cleaner
end

local function onCleanCum(worldObjects, playerObj, square)
	if playerObj == nil or square == nil then return end
	if type(ISWorldObjectContextMenu) == "table"
			and type(ISWorldObjectContextMenu.doCleanBlood) == "function" then
		ISWorldObjectContextMenu.doCleanBlood(playerObj, square)
	end
end

-- Add a "Clean cum" entry for squares that have cum but no blood/grime. When
-- the tile also has blood/grime, vanilla already shows "Clean Blood" and our
-- ISCleanBlood hook removes the cum as part of that action.
local function onFillWorldObjectContextMenu(playerIndex, context, worldObjects, test)
	if test then return end
	local playerObj = getSpecificPlayer(playerIndex)
	if playerObj == nil or playerObj:isDead() then return end

	local square = nil
	for _, obj in ipairs(worldObjects or {}) do
		if type(obj.getSquare) == "function" then
			square = obj:getSquare()
			if square ~= nil then break end
		end
	end
	if square == nil or not ZomboLewdSquareHasCum(square) then return end
	if type(square.haveStains) == "function" and square:haveStains() then return end
	if not hasCleaningSupplies(playerObj) then return end

	context:addOption(getText("ContextMenu_CleanCum"), worldObjects, onCleanCum, playerObj, square)
end
Events.OnFillWorldObjectContextMenu.Add(onFillWorldObjectContextMenu)

local function install()
	if type(ISCleanBlood) == "table" and type(ISCleanBlood.complete) == "function"
			and not ISCleanBlood.zomboLewdCumHooked then
		local baseComplete = ISCleanBlood.complete
		function ISCleanBlood:complete()
			local result = baseComplete(self)
			ZomboLewdRemoveCumFromSquare(self.square)
			return result
		end
		ISCleanBlood.zomboLewdCumHooked = true
	end

	if type(ISWorldObjectContextMenu) == "table"
			and type(ISWorldObjectContextMenu.canCleanBlood) == "function"
			and not ISWorldObjectContextMenu.zomboLewdCumHooked then
		local baseCan = ISWorldObjectContextMenu.canCleanBlood
		function ISWorldObjectContextMenu.canCleanBlood(playerObj, square)
			if baseCan(playerObj, square) then return true end
			return square ~= nil and ZomboLewdSquareHasCum(square) and hasCleaningSupplies(playerObj)
		end
		ISWorldObjectContextMenu.zomboLewdCumHooked = true
	end
end

install()
Events.OnGameStart.Add(install)

---@diagnostic disable: unnecessary-if
---@diagnostic disable: param-type-mismatch
local IsoObject = IsoObject

local cumSprites = {
	"cum_floor_large_01",
	"cum_floor_large_02",
	"cum_floor_large_03"
}

return function(action, parameter)
	action.character:playSound("ZomboLewdCum")

	local character = action.character
	if not character then return end

	-- Do not use character:getSquare(): while a scene runs, realignActor() writes
	-- X/Y every frame and the cached square can still point at the old spot, so
	-- the stain would pop up several tiles away. Use the character's current
	-- coordinates instead (getGridSquare floors them).
	local square = getCell():getGridSquare(character:getX(), character:getY(), character:getZ())
	if not square then return end

	local randSpriteId = ZombRand(1, #cumSprites + 1)
	local sprite = cumSprites[randSpriteId]

	-- addBloodSplat() is the vanilla blood system: it always uses blood textures
	-- and cannot take a custom sprite, so it is not used here. The pack's
	-- cum_floor_large_* sprites are floor decals, added as tile objects instead.
	local cum = IsoObject.new(square, sprite, sprite)
	if cum then
		cum:setCustomColor(1, 1, 1, 1)
		-- Tag it so the cleaning hooks (ZomboLewdCumCleanup) can find and remove it.
		local ok, md = pcall(cum.getModData, cum)
		if ok and type(md) == "table" then md.zomboLewdCum = true end
		square:AddTileObject(cum)
	end
end

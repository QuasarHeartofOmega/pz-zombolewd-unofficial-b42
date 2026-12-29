---@diagnostic disable: unnecessary-if
local ClothHandler     = require("ZomboLewd/ZomboLewdClothHandler")
local penis_tag = ZombolewdRegistries.item_penis

local BOTTOM_LOCATIONS = {
    ItemBodyLocation.FULL_SUIT,
    ItemBodyLocation.FULL_SUIT_HEAD,
    ItemBodyLocation.FULL_SUIT_HEAD_SCBA,
    ItemBodyLocation.FULL_ROBE,
    ItemBodyLocation.BOILERSUIT,
    ItemBodyLocation.BATH_ROBE,
    ItemBodyLocation.BODY_COSTUME,
    ItemBodyLocation.TORSO1LEGS1,
    ItemBodyLocation.UNDERWEAR,
    ItemBodyLocation.UNDERWEAR_BOTTOM,
    ItemBodyLocation.UNDERWEAR_EXTRA1,
    ItemBodyLocation.UNDERWEAR_EXTRA2,
    ItemBodyLocation.SKIRT,
    ItemBodyLocation.LONG_SKIRT,
    ItemBodyLocation.PANTS_EXTRA,
    ItemBodyLocation.PANTS_SKINNY,
    ItemBodyLocation.PANTS,
    ItemBodyLocation.SHORTS_SHORT,
    ItemBodyLocation.SHORT_PANTS,
    ItemBodyLocation.DRESS,
    ItemBodyLocation.LONG_DRESS,
}

local BODYPART_GROIN   = BloodBodyPartType.Groin

local SKIN_COLORS = {
	TYPE_1 = ImmutableColor.new(1.0, 1.0, 1.0),
	TYPE_2 = ImmutableColor.new(0.9607, 0.8980, 0.7764),
	TYPE_3 = ImmutableColor.new(0.8196, 0.7215, 0.6),
	TYPE_4 = ImmutableColor.new(0.5098, 0.3960, 0.1882),
	TYPE_5 = ImmutableColor.new(0.34, 0.2862, 0.1803),
	ZOMBIE_TYPE_1 = ImmutableColor.new(0.7176, 0.7215, 0.6980),
	ZOMBIE_TYPE_2 = ImmutableColor.new(0.8705, 0.8705, 0.8705),
	ZOMBIE_TYPE_3 = ImmutableColor.new(0.8196, 0.8117, 0.7803),
	ZOMBIE_TYPE_4 = ImmutableColor.new(0.4509, 0.4156, 0.4039),
}

tasks = table.newarray({})

local ZombieGenitalQueue = table.newarray({})

-- Genital setup work is spread over ticks so a big horde cannot cause a hitch.
local ZOMBIE_QUEUE_BUDGET = 100
-- Drop a zombie that never finishes outfit init (removed shell, ALife cleanup,
-- etc.) instead of keeping it in the OnTick queue forever.
local ZOMBIE_QUEUE_MAX_AGE = 600

---@alias ZL_PenisVisual ItemVisual

---@param callback function
---@param ticks integer How many ticks till the task is called.
function zl_add_task(ticks, callback)
	local tasks = tasks
	tasks[#tasks+1] = {
		callback = callback,
		remaining_ticks = ticks
	}
end

---@param task_index integer
function zl_remove_task(task_index)
	local last_index = #tasks

	tasks[task_index] = tasks[last_index]
	tasks[last_index] = nil
end

local function zl_update_tasks(_)
	if #tasks == 0 then return end

	-- No per-tick table allocation: swap-remove finished tasks in place.
	local index = 1
	while index <= #tasks do
		local task = tasks[index]
		task.remaining_ticks = task.remaining_ticks - 1
		if task.remaining_ticks <= 0 then
			local last_index = #tasks
			tasks[index] = tasks[last_index]
			tasks[last_index] = nil
			task.callback()
		else
			index = index + 1
		end
	end
end

---@param item_visual ItemVisual
---@param body_part BloodBodyPartType
---@return boolean
local function zl_is_item_exposed(item_visual, body_part)
	local hole = item_visual:getHole(body_part)
	if hole <= 0.0 then
		return false
	end
	local patch_value = 0.0
	---Add every patch value, if the result turns bigger than 0, then its not covered.
	patch_value = patch_value + item_visual:getBasicPatch(body_part)
	patch_value = patch_value + item_visual:getDenimPatch(body_part)
	patch_value = patch_value + item_visual:getLeatherPatch(body_part)

	if patch_value > 0.0 then
		return false
	else
		return true
	end
end

---@param item_visuals ItemVisual[]
---@param body_part BloodBodyPartType
---@return boolean
local function zl_is_every_item_exposed(item_visuals, body_part)
	for item_index = 1, #item_visuals do
		local item_visual = item_visuals[item_index]
		if not zl_is_item_exposed(item_visual, body_part) then
			return false
		end
	end

	return true
end

---@param character IsoGameCharacter
---@param item_locations ItemBodyLocation[]
---@param body_part BloodBodyPartType 
---@return boolean
local function zl_are_locations_exposed(character, item_locations, body_part)
	local matched_items = table.newarray({}) ---@type ItemVisual[]

	---This caches the locations names to string, so we can save some overhead.
	local item_target_location_name = {} ---@type string[]
	for index = 1, #item_locations do
		item_target_location_name[#item_target_location_name+1] = item_locations[index]:toString()
	end

	local item_visuals = ItemVisuals:new()
	character:getItemVisuals(item_visuals)
	for item_index = 0, item_visuals:size() - 1 do
		local item_visual = item_visuals:get(item_index) --[[@as ItemVisual]]

		---The dynamically-created penis visual has no script item, so
		---getScriptItem() can return nil here, which would crash when
		---trying to call :getBodyLocation() on it.
		local item_script = item_visual:getScriptItem()
		local item_body_location = item_script and item_script:getBodyLocation()

		if item_body_location then
			local item_body_location_name = item_body_location:toString()

			for body_index = 1, #item_target_location_name do
				local location_name = item_target_location_name[body_index]
				if item_body_location_name == location_name then
					matched_items[#matched_items+1] = item_visual
				end
			end
		end
	end
	item_visuals:clear()  --Making sure that we don't end up with a memory leak here.

	return zl_is_every_item_exposed(matched_items, body_part)
end

---Same as are_locations_exposed(), but uses ItemVisuals directly, instead of a character.
---@param item_visuals ItemVisuals
---@param item_locations ItemBodyLocation[]
---@param body_part BloodBodyPartType 
---@return boolean
function zl_are_items_locations_exposed(item_visuals, item_locations, body_part)
	local matched_items = table.newarray({}) ---@type ItemVisual[]

	local item_target_location_name = {} ---@type string[]
	for index = 1, #item_locations do
		item_target_location_name[#item_target_location_name+1] = item_locations[index]:toString()
	end

	for item_index = 0, item_visuals:size() - 1 do
		local item_visual = item_visuals:get(item_index) --[[@as ItemVisual]]

		---The dynamically-created penis visual has no script item, so
		---getScriptItem() can return nil here, which would crash when
		---trying to call :getBodyLocation() on it.
		local item_script = item_visual:getScriptItem()
		local item_body_location = item_script and item_script:getBodyLocation()

		if item_body_location then
			local item_body_location_name = item_body_location:toString()

			for body_index = 1, #item_target_location_name do
				---The location returned is an enum we can't use.
				---So, we must transform it into a string we can use.
				local location_name = item_target_location_name[body_index]
				if item_body_location_name == location_name then
					matched_items[#matched_items+1] = item_visual
				end
			end
		end
	end

	return zl_is_every_item_exposed(matched_items, body_part)
end

---@param character IsoGameCharacter
---@return HumanVisual | nil
local function zl_try_get_character_human_visual(character)
	if character:isAnimal() then return nil end

	local human_visual = nil

	---@diagnostic disable-next-line: undefined-field
	if character.getHumanVisual then ---@cast character IsoPlayer | IsoZombie
		human_visual = character:getHumanVisual()
	else
		human_visual = character:getDescriptor():getHumanVisual()
	end

	return human_visual
end

---@param character IsoGameCharacter
---@return ItemVisuals | nil
local function zl_try_get_item_visuals(character)
	---Используем HumanVisual:getBodyVisuals() и для игроков, и для зомби: это
	---тот список, который реально рисует рендер и в который штатно добавляют
	---доп. элементы тела (см. addBodyVisualFromItemType в ваниле). А зомбиный
	---getItemVisuals() движок прогоняет через WornItems.setFromItemVisuals,
	---превращая визуал пениса в настоящий предмет в инвентаре зомби.
	local human_visual = zl_try_get_character_human_visual(character)
	if human_visual then
		return human_visual:getBodyVisuals()
	end

	return nil
end

---@param item_visuals ItemVisuals
---@return ItemVisual | nil
local function zl_find_penis_visual(item_visuals)
	for item_index = 0, item_visuals:size() - 1 do
		local item_visual = item_visuals:get(item_index) --[[@as ItemVisual]]
		if item_visual then
			local item_script = item_visual:getScriptItem()
			---The dynamically-created penis visual has no script item, so
			---getScriptItem() can return nil here, which would crash when
			---trying to call :getTags() on it.
			if item_script then
				local item_tags = item_script:getTags()

				if item_tags and item_tags:contains(penis_tag) then
					return item_visual
				end
			end
		end
	end

	return nil
end

---@param human_visual HumanVisual
---@return ImmutableColor
local function zl_get_skin_color(human_visual)
	local skin_tint = human_visual:getSkinColor()

	if skin_tint:getRedFloat() >= 0.98 and skin_tint:getGreenFloat() >= 0.98 and skin_tint:getBlueFloat() >= 0.98 then
		if human_visual:isZombie() then
			local texture_choice = human_visual:getSkinTextureIndex()

			if texture_choice == 0 then
				skin_tint = SKIN_COLORS.ZOMBIE_TYPE_1
			elseif texture_choice == 1 then
				skin_tint = SKIN_COLORS.ZOMBIE_TYPE_2
			elseif texture_choice == 2 then
				skin_tint = SKIN_COLORS.ZOMBIE_TYPE_3
			elseif texture_choice == 3 then
				skin_tint = SKIN_COLORS.ZOMBIE_TYPE_4
			end
		else
			local texture_choice = human_visual:getSkinTextureIndex()

			if texture_choice == 0 then
				skin_tint = SKIN_COLORS.TYPE_1
			elseif texture_choice == 1 then
				skin_tint = SKIN_COLORS.TYPE_2
			elseif texture_choice == 2 then
				skin_tint = SKIN_COLORS.TYPE_3
			elseif texture_choice == 3 then
				skin_tint = SKIN_COLORS.TYPE_4
			elseif texture_choice == 4 then
				skin_tint = SKIN_COLORS.TYPE_5
			end
		end
	end

	return skin_tint
end


---@param character IsoGameCharacter
---@return boolean
local function zl_has_penis(character)
	local item_visuals = zl_try_get_item_visuals(character)

	if not item_visuals then
		--DebugLog.log("[ZlPenisHandler has_penis]: Was unable to acquire item visuals.")
		return false
	end

	return zl_find_penis_visual(item_visuals) ~= nil
end

---@param penis_visual ZL_PenisVisual
local function zl_hide_penis(penis_visual)
	penis_visual:setTextureChoice(0)
	local current_head_type = penis_visual:getDecal(penis_visual:getClothingItem())

	if current_head_type ~= "" then
		penis_visual:setDecal("")
	end
end

---@param penis_visual ZL_PenisVisual
---@param human_visual HumanVisual
---@param custom_color ImmutableColor | nil
local function zl_show_penis(penis_visual, human_visual, custom_color)
	--DebugLog.log("[ZlPenisHandler (step 5) zl_show_penis]")
	penis_visual:setTextureChoice(1)

	if custom_color then
		penis_visual:setTint(custom_color)
	else
		local skin_tint = zl_get_skin_color(human_visual)
		penis_visual:setTint(skin_tint)
	end	
end

---@param human_visual HumanVisual | nil
---@return ItemVisual | nil
function zl_create_penis_visual(human_visual)
	---Pick the penis item matching the character skin tone (Penis1..Penis5).
	local skin_index = 1
	if human_visual then
		skin_index = human_visual:getSkinTextureIndex() + 1
		if skin_index < 1 then skin_index = 1 end
		if skin_index > 5 then skin_index = 5 end
	end

	local penis_fulltype = "Zombolewd.Penis" .. skin_index
	local penis_item = getScriptManager():FindItem(penis_fulltype)
	if not penis_item then
		--DebugLog.log("[ZlPenisHandler zl_create_penis_visual]: Was unable to get penis item.")
		return nil
	end

	local penis_visual = ItemVisual.new()
	---Without an item type the visual has no script item: no model is rendered
	---and it has no zombolewd:penis tag, so zl_find_penis_visual() can never
	---find it again (the penis would be re-added every clothing update).
	penis_visual:setItemType(penis_fulltype)
	penis_visual:setClothingItemName(penis_item:getClothingItem())
	penis_visual:setTextureChoice(1) ---Sets the default texture of the visual
	return penis_visual
end

---Integration point for body-mod compatibility hacks (see ZLrasBodyMod.lua).
---Returns whether ZomboLewd's dynamically-added penis should be rendered for
---this character. The default honours the vanilla clothing exposure check;
---compatibility modules may override this global at runtime.
---@param character IsoGameCharacter
---@param exposed boolean result of zl_are_locations_exposed()
---@return boolean
if type(ZomboLewdPenisVisibleOverride) ~= "function" then
	function ZomboLewdPenisVisibleOverride(character, exposed)
		return exposed
	end
end

---@param character IsoGameCharacter
---@return boolean success
function zl_add_penis(character)
	---Animals don't have support for 3D clothing, meaning dynamic genitals, so
	---we just return true since we can't do nothing about. (for now)
	if character:isAnimal() then
		return true
	end
    --DebugLog.log("[ZlPenisHandler (step 3) zl_add_penis]")

	---The character already has a penis. So we will skip this action.
	if zl_has_penis(character) then
		return true
	end

	local item_visuals = zl_try_get_item_visuals(character)
	local human_visual = zl_try_get_character_human_visual(character)
	local penis_visual = zl_create_penis_visual(human_visual)

	if not item_visuals then
		--DebugLog.log("[ZlPenisHandler zl_add_penis ERROR]: Was unable to get item visuals.")
		return false
	end

	if not penis_visual then
		--DebugLog.log("[ZlPenisHandler zl_add_penis ERROR]: Was unable to add penis.")
		return false
	end

	if not human_visual then
		--DebugLog.log("[ZlPenisHandler zl_add_penis ERROR]: Was unable to acquire HumanVisual.")
		return false
	end

	---Decide visibility from the character's worn clothing (the same source
	---zl_update_penis uses). Checking human_visual:getBodyVisuals() here missed
	---the actual clothing list, so a freshly added penis could start visible
	---through intact clothes and only disappear on the next hit/clothing update.
	local is_exposed = zl_are_locations_exposed(character, BOTTOM_LOCATIONS, BODYPART_GROIN)
	if ZomboLewdPenisVisibleOverride(character, is_exposed) then
		zl_show_penis(penis_visual, human_visual)
	else
		zl_hide_penis(penis_visual)
	end

	---@diagnostic disable-next-line: param-type-mismatch
	item_visuals:add(penis_visual)

	character:resetModelNextFrame()

	return true
end

---@param character IsoGameCharacter
---@return boolean success
local function zl_update_penis(character)
	---Animals don't have support for 3D clothing, meaning dynamic genitals, so
	---we just return true since we can't do nothing about. (for now)
	if character:isAnimal() then return true end

	local item_visuals = zl_try_get_item_visuals(character)

	if not item_visuals then
		--DebugLog.log("[ZlPenisHandler update_penis]: Was unable to acquire item visuals.")
		return false
	end

	local penis_visual = zl_find_penis_visual(item_visuals)

	if not penis_visual then
		--DebugLog.log("[ZlPenisHandler update_penis]: Character doesn't have a penis to update.")
		return false
	end

	local is_exposed = zl_are_locations_exposed(character, BOTTOM_LOCATIONS, BODYPART_GROIN)
	if ZomboLewdPenisVisibleOverride(character, is_exposed) then
		local human_visual = zl_try_get_character_human_visual(character)

		if not human_visual then
			--DebugLog.log("[ZlPenisHandler update_penis]: Was unable to acquire HumanVisual.")
			return false
		end

		zl_show_penis(penis_visual, human_visual)
	else
		zl_hide_penis(penis_visual)
	end
	character:resetModelNextFrame()

	return true
end

---Extended method of update_penis(). Unlike it, you will need to use resetModelNextFrame() manually if you
---want to properly update the character's visuals.
---@param human_visual HumanVisual
---@param item_visuals ItemVisuals
function zl_update_penis_ext(penis_visual, human_visual, item_visuals)
	--DebugLog.log("[ZlPenisHandler (step 4) zl_update_penis_ext]")
	local is_exposed = zl_are_items_locations_exposed(item_visuals, BOTTOM_LOCATIONS, BODYPART_GROIN)
	if is_exposed then
		--DebugLog.log("[ZlPenisHandler zl_update_penis_ext] show penis")
		zl_show_penis(penis_visual, human_visual)
	else
		--DebugLog.log("[ZlPenisHandler zl_update_penis_ext] hide penis")
		zl_hide_penis(penis_visual)
	end
end

---@param character IsoGameCharacter
local function zl_clothing_updated(character)	
	if zl_has_penis(character) then
        --DebugLog.log("[ZlPenisHandler (step 2) zl_clothing_updated]: zl_has_penis return true -> update penis.")
		zl_update_penis(character)
    else
        --DebugLog.log("[ZlPenisHandler (step 2) zl_clothing_updated]: zl_has_penis return false - add penis.")
		zl_add_penis(character)
	end
end

---@param character IsoGameCharacter
local function zl_clothing_add_to_task(character)
	---The way this event is triggered is weird, because most of the time it doesn't have
	---the current proper clothing reflected to its character, so it's best that we add
	---a task to do this 1 tick later. To ensure that the character has it's clothing as it should.
    --DebugLog.log(string.format("[ZlPenisHandler (step 1) zl_clothing_add_to_task] charecter ID: %d", tostring(character:getID())))
	---- If female - no need
	if character:isFemale() then
        return
    end

    local task = function()
		zl_clothing_updated(character)
	end

    zl_add_task(1, task)
end     


---@param zombie IsoZombie
function zl_setup_callback(zombie)
	zombie:setVariable("zombolewd_genital_init", true)

	---The stored decision can be stale (the shell may have received its gender
	---after setup), so re-check the current gender here as a fallback.
	local female = zombie:isFemale()
	zombie:setVariable("zombolewd_has_penis", not female)
	if not female then
		zl_add_penis(zombie)
	end
end

---@param zombie IsoZombie
function zl_setup_zombie_genitals(zombie)
	---No sandbox settings in the fork, so simply: every male zombie has a penis.
	zombie:setVariable("zombolewd_has_penis", not zombie:isFemale())

	---I don't know how, I don't know why. But for some god damn reason even after the outfit
	---has been initalized, the game decides its a good idea to do it AGAIN. And erase all the
	---modifications we made. Even though it is not supposed to.
	---So to avoid this problem we wait 5 ticks, and then do our thing.

	zl_add_task(5, function()
		zl_setup_callback(zombie)
		zombie:resetModelNextFrame()
	end)
end

---@param zombie IsoZombie
local function zl_queue_zombie(zombie)
	-- Never queue the same zombie twice (OnZombieCreate + a task can both hit it).
	if zombie:getVariableBoolean("zombolewd_genital_queued") then return end
	zombie:setVariable("zombolewd_genital_queued", true)
	ZombieGenitalQueue[#ZombieGenitalQueue + 1] = { zombie = zombie, age = 0 }
end

---@param zombie IsoZombie
local function zl_check_zombie_genitals(zombie)
	---Already processed, don't do it again.
	if zombie:getVariableBoolean("zombolewd_genital_init") then
		return
	end

	---Wait untill the zombie's outfit is properly initialized before touching it.
	if zombie:isPersistentOutfitInit() then
		zl_setup_zombie_genitals(zombie)
	else
		zl_queue_zombie(zombie)
	end
end

---@param _ any
local function zl_update_zombie_queue(_)
	if #ZombieGenitalQueue == 0 then return end

	-- Bounded work per tick; stale entries are pruned so the queue cannot grow
	-- forever and make every OnTick walk an ever-longer list (the source of the
	-- stutter after long sessions).
	local budget = ZOMBIE_QUEUE_BUDGET
	local index = 1
	while index <= #ZombieGenitalQueue and budget > 0 do
		budget = budget - 1
		local entry = ZombieGenitalQueue[index]
		local zombie = entry and entry.zombie
		local remove = false

		if zombie == nil then
			remove = true
		else
			entry.age = (entry.age or 0) + 1
			local okDead, dead = pcall(zombie.isDead, zombie)
			local okSquare, square = pcall(zombie.getSquare, zombie)
			if (okDead and dead == true)
					or (okSquare and square == nil)
					or entry.age > ZOMBIE_QUEUE_MAX_AGE then
				remove = true
			elseif zombie:isPersistentOutfitInit() then
				zl_check_zombie_genitals(zombie)
				remove = true
			end
		end

		if remove then
			if zombie ~= nil and type(zombie.setVariable) == "function" then
				pcall(zombie.setVariable, zombie, "zombolewd_genital_queued", false)
			end
			local last_index = #ZombieGenitalQueue
			ZombieGenitalQueue[index] = ZombieGenitalQueue[last_index]
			ZombieGenitalQueue[last_index] = nil
			-- Do not advance: the swapped-in entry is processed next.
		else
			index = index + 1
		end
	end
end

---@param player IsoPlayer
local function zl_on_player_create(_, player)
	if not player:isFemale() then
		zl_update_penis(player)
	end
end

---@param zombie IsoZombie
local function on_zombie_create(zombie)
	zl_add_task(1, function() zl_check_zombie_genitals(zombie) end)
end

--- Called by ZomboLewdClothHandler after a zombie's clothes are rebuilt.
-- Vanilla OnClothingUpdated must not be fired for zombies (its handlers expect
-- an IsoPlayer and throw), so the refresh is exposed directly instead.
function ZomboLewdPenisClothingUpdated(character)
	if character == nil then return end
	if type(character.isAnimal) == "function" and character:isAnimal() then return end
	zl_add_task(1, function()
		if character:isFemale() then return end
		zl_clothing_updated(character)
	end)
end

Events.OnClothingUpdated.Add(zl_clothing_add_to_task)
Events.OnCreatePlayer.Add(zl_on_player_create)
Events.OnZombieCreate.Add(on_zombie_create)
Events.OnTick.Add(zl_update_tasks)
Events.OnTick.Add(zl_update_zombie_queue)

---In certain cases, attacks against zombies can tear their clothes off.
---And with it comes a chance of the penis suddenly getting exposed.
Events.OnHitZombie.Add(function(zombie)
	if zl_has_penis(zombie) then
		zl_update_penis(zombie)
	end
end)

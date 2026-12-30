---@diagnostic disable: unnecessary-if
--[[
  Overview of ActionEvents hooks for animation sequences:
    • Perform      – after animation completes successfully
    • Start        – when animation begins
    • Stop         – if animation is cancelled
    • Update       – each frame while animation runs
    • WaitToStart  – while animation is pending start
]]

-- Guard against double registration: this file may be auto-loaded by the game and
-- also required explicitly from client/ModOptionsZomboLewd.lua.
if _G.ZomboLewdApplyBasicTraitsLoaded then return end
_G.ZomboLewdApplyBasicTraitsLoaded = true

local ZomboLewd = require("ZomboLewd/ZomboLewd")
local ZLCompat  = require("ZomboLewd/ZLCompat")
-- u7 (problem 11): the shared authority core — the SP drain kill runs the SAME
-- function the MP server command runs (ZLCore.drain).
local okZLCore, ZLCoreMod = pcall(require, "ZomboLewd/ZLCore")
local function zlCore()
	if okZLCore and ZLCoreMod ~= nil then return ZLCoreMod end
	return _G.ZLCore
end
---@type table
local ActionEvents = ZomboLewd.AnimationHandler.ActionEvents

-- Options have to be read at call time: this file can be loaded before
-- ModOptionsZomboLewd.lua registers them, and getOptions() may be nil then.
local function getOptions()
    if type(PZAPI) ~= "table" or type(PZAPI.ModOptions) ~= "table" then return nil end
    local ok, opts = pcall(PZAPI.ModOptions.getOptions, PZAPI.ModOptions, "ZomboLewdFramework")
    if not ok then return nil end
    return opts
end

local function optionEnabled(name)
    local opts = getOptions()
    if opts == nil or type(opts.getOption) ~= "function" then return false end
    local ok, option = pcall(opts.getOption, opts, name)
    if not ok or option == nil or type(option.getValue) ~= "function" then return false end
    return option:getValue() == true
end

--- Read a numeric option (slider) with a fallback default.
local function optionNumber(name, default)
    local opts = getOptions()
    if opts == nil or type(opts.getOption) ~= "function" then return default end
    local ok, option = pcall(opts.getOption, opts, name)
    if not ok or option == nil or type(option.getValue) ~= "function" then return default end
    local value = tonumber(option:getValue())
    if value == nil then return default end
    return value
end

-- u2: options were re-read through PZAPI (2 pcall each) 4x per actor per tick.
local optCache, optCacheAt = nil, 0
local function sceneOptions()
	local now = getTimestampMs()
	if optCache and now - optCacheAt < 1000 then return optCache end
	optCache = {
		fitness = optionEnabled("box_SFitness"),
		cure    = optionEnabled("box_SCureZ"),
		stress  = optionNumber("slider_StressDecrease", 0.002),
		panic   = optionNumber("slider_PanicDecrease", 0.005),
		unhappy = optionNumber("slider_UnhappinessDecrease", 2),
	}
	optCacheAt = now
	return optCache
end

-- u3: feed gate. The heal had no living-target check and no once-per-target
-- marker, so corpses could be farmed indefinitely.
local function zlCanFeed(target)
	local dead = type(target.isDead) == "function" and target:isDead() or false
	local fake = type(target.isFakeDead) == "function" and target:isFakeDead() or false
	local md = type(target.getModData) == "function" and target:getModData() or {}
	local necro = type(target.getVariableBoolean) == "function"
		and target:getVariableBoolean("ZomboLewdNecroScene") or false
	return ZLCompat.mayFeed(dead == true, fake == true, md.zomboLewdDrained == true, necro == true)
end

-- Adjusts stress, unhappiness, boredom etc during ongoing animations
table.insert(ActionEvents.Update, function(action)
	local character = action.character
	if not action.character:isZombie() then 		
		-- u4: time-based stat deltas. Slider rates keep their u3 meaning
		-- ("per tick at 60 fps"); dt is the real elapsed time and is clamped
		-- inside ZLCompat.frameDelta so a pause/tab-out cannot dump a burst.
		local now = getTimestampMs()
		local dt = action.zlStatMs and (now - action.zlStatMs) or 0
		action.zlStatMs = now
		local otherAction = action.otherAction
		local stats = character:getStats()
		local bodyDamage = character:getBodyDamage()
		local unhappiness = stats:get(CharacterStat.UNHAPPINESS)
		local stress = stats:get(CharacterStat.STRESS)
		local panic = stats:get(CharacterStat.PANIC)
		local boredom = stats:get(CharacterStat.BOREDOM)
		local wetness = stats:get(CharacterStat.WETNESS)

		--- Gender hating logic
		if action.otherActions then
			for _, otherAction in ipairs(action.otherActions) do
				local otherCharacter = otherAction.character

				if otherCharacter ~= character and character:hasTrait(ZombolewdRegistries.Misogynist) then
					if otherCharacter:isFemale() then
						stress = stress + ZLCompat.frameDelta(0.002, dt)
						unhappiness = unhappiness + ZLCompat.frameDelta(0.005, dt)
					end
				end

				if otherCharacter ~= character and character:hasTrait(ZombolewdRegistries.Misandrist) then
					if not otherCharacter:isFemale() then
						stress = stress + ZLCompat.frameDelta(0.002, dt)
						unhappiness = unhappiness + ZLCompat.frameDelta(0.005, dt)
					end
				end
			end
		end

		if character:hasTrait(ZombolewdRegistries.Sexaddict) then
			stress = stress - ZLCompat.frameDelta(0.002, dt)
			unhappiness = unhappiness - ZLCompat.frameDelta(0.005, dt)
		end
		if sceneOptions().fitness then
			-- u6: XP rates keep the "per tick at 60 fps" meaning, scaled by dt.
			character:getXp():AddXP(Perks.Fitness, ZLCompat.frameDelta(0.05, dt))
			character:getXp():AddXP(Perks.Strength, ZLCompat.frameDelta(0.02, dt))
		end
		--- Decrease stress/panic/unhappiness (configurable in ModOptionsZomboLewd.lua)
		--- u4: scaled by real elapsed time, not by frame count.
		stress = stress - ZLCompat.frameDelta(sceneOptions().stress, dt)
		panic = panic - ZLCompat.frameDelta(sceneOptions().panic, dt)
		unhappiness = unhappiness - ZLCompat.frameDelta(sceneOptions().unhappy, dt)
		--- Decrease boredom
		boredom = boredom - ZLCompat.frameDelta(0.002, dt)
		--- Increase wetness
		if wetness < 40 then
			wetness = wetness + ZLCompat.frameDelta(0.1, dt)
		end	
		stats:set(CharacterStat.UNHAPPINESS, unhappiness)
		stats:set(CharacterStat.STRESS,stress)
		stats:set(CharacterStat.PANIC,panic)
		stats:set(CharacterStat.BOREDOM,boredom)
		stats:set(CharacterStat.WETNESS,wetness)
	end
end)

table.insert(ActionEvents.Perform, function(action)
	DebugLog.log("[Zombolewd] /ApplyBasicTraits.lua/ perform")
	local character = action.character
	local otherAction = action.otherAction
	if not character:isZombie() then 
		local stats = character:getStats()	
		local bodyDamage = character:getBodyDamage()
		local unhappiness = stats:get(CharacterStat.UNHAPPINESS)
		local stress = stats:get(CharacterStat.STRESS)
		local panic = stats:get(CharacterStat.PANIC)		
		if action.otherActions then
			for _, otherAction in ipairs(action.otherActions) do
				local otherCharacter = otherAction.character
				if otherCharacter ~= character and otherCharacter:isZombie() then
					if action.character:hasTrait(ZombolewdRegistries.Necrophiliac) then
						DebugLog.log("[Zombolewd] Apply Necrophiliac trait")
						unhappiness = unhappiness - sceneOptions().unhappy*3
						stress = stress - sceneOptions().stress*3
						panic = panic - sceneOptions().panic*3
					end
					if sceneOptions().cure then
						DebugLog.log("[Zombolewd] Try to cure zombification")  
						DebugLog.log(string.format("ZOMBIE_INFECTION level: %s", tostring(stats:get(CharacterStat.ZOMBIE_INFECTION))))   
						DebugLog.log(string.format("ZOMBIE_FEVER level: %s", tostring(stats:get(CharacterStat.ZOMBIE_FEVER))))
						-- In B42 the zombie infection lives on the BodyPart objects and
						-- BodyDamage.Update() re-derives `infected` from them every tick.
						-- Clearing only BodyDamage.setInfected() is undone immediately, so
						-- clear every part too before zeroing the stat.
						if bodyDamage then
							local parts = nil
							if type(bodyDamage.getBodyParts) == "function" then
								local ok, list = pcall(bodyDamage.getBodyParts, bodyDamage)
								if ok then parts = list end
							end
							local cleared = 0
							if parts ~= nil and type(parts.size) == "function" then
								for i = 0, parts:size() - 1 do
									local part = parts:get(i)
									if part ~= nil then
										if type(part.SetInfected) == "function" then
											pcall(part.SetInfected, part, false)
											cleared = cleared + 1
										end
										if type(part.SetFakeInfected) == "function" then
											pcall(part.SetFakeInfected, part, false)
										end
										if type(part.DisableFakeInfection) == "function" then
											pcall(part.DisableFakeInfection, part)
										end
									end
								end
							end
							DebugLog.log(string.format("Cleared zombie infection on %d body part(s)", cleared))
							if type(bodyDamage.setInfected) == "function" then
								pcall(bodyDamage.setInfected, bodyDamage, false)
							end
							if type(bodyDamage.setIsFakeInfected) == "function" then
								pcall(bodyDamage.setIsFakeInfected, bodyDamage, false)
							end
							if type(bodyDamage.setReduceFakeInfection) == "function" then
								pcall(bodyDamage.setReduceFakeInfection, bodyDamage, false)
							end
						end
						stats:reset(CharacterStat.ZOMBIE_INFECTION)
						DebugLog.log(string.format("ZOMBIE_INFECTION new level: %s", tostring(stats:get(CharacterStat.ZOMBIE_INFECTION))))
					end
				end
				if otherCharacter ~= character and action.character:hasTrait(ZombolewdRegistries.Succuby) then	
					DebugLog.log("[Zombolewd] Apply Succuby trait")		
					-- u1: only mark the target here. The kill is resolved on completion
					-- (Complete handler below) and never from the abort path.
					if zlCanFeed(otherCharacter) then
						if otherCharacter:isZombie() then
							otherCharacter:setVariable("MustDie", true)
						end
						bodyDamage:RestoreToFullHealth()
					end
				end
			end
		end
		stats:set(CharacterStat.UNHAPPINESS, unhappiness)
		stats:set(CharacterStat.STRESS,stress)
		stats:set(CharacterStat.PANIC,panic)
	end
end)

-- u1: drain resolution. The Succuby marker is written from Update, but the target
-- may only die once the scene actually completed: cancellations, queue loss and
-- remote partners must never be killed.
table.insert(ActionEvents.Complete, function(action)
	local character = action.character
	if character == nil or character:isZombie() then return end
	local hasTrait = character:hasTrait(ZombolewdRegistries.Succuby)
	local md = character:getModData()
	for _, otherAction in ipairs(action.otherActions or {}) do
		local target = otherAction.character
		if target ~= nil and target ~= character
				and not (type(target.isDead) == "function" and target:isDead())
				and ZLCompat.mayDrain(target:isZombie(), hasTrait, action.completed == true and md.zomboLewdSceneCompleted == true, false) then
			DebugLog.log("[Zombolewd] Succuby drain resolved on a completed scene")
			if isClient() then
				-- u3: the kill is server-authoritative in MP; a client-side Kill
				-- on a server-owned zombie desyncs or gets reverted. The server
				-- runs the SAME core (ServerCommands.Drain -> ZLCore.drain).
				sendClientCommand(getPlayer(), ZomboLewdConfig.CommandName, "Drain",
					{ id = target:getOnlineID() })
			else
				-- u7 (problem 11): the SP branch used to duplicate the drain
				-- side effects inline. It now runs ZLCore.drain — the same core
				-- as the MP server command (once-per-target zomboLewdDrained
				-- marker on modData + reach gate + kill sequence). The MP-only
				-- refuseLivingShell opt is intentionally omitted here: it
				-- guards other clients' copies of a networked shell; in SP the
				-- live-verified succubus flow (kill -> A-Life reacts) must keep
				-- working, see the note in ZLCore.drain. No inline fallback
				-- copy: a second implementation of the drain sequence is
				-- exactly the divergence u7 removes (tests/u7_parity_test).
				local core = zlCore()
				if core ~= nil and type(core.drain) == "function" then
					core.drain(character, target)
				end
			end
			pcall(target.setVariable, target, "MustDie", false)
		end
	end
end)

-- u2: a completion marker must never survive into the next scene.
table.insert(ActionEvents.Start, function(action)
	local character = action.character
	if character == nil then return end
	local md = character:getModData()
	if md then md.zomboLewdSceneCompleted = nil end
	-- u4: the first Update tick of a scene must not see the previous scene clock.
	action.zlStatMs = nil
end)

-- u1: the completion marker describes one scene, not the whole session.
table.insert(ActionEvents.Stop, function(action)
	local character = action.character
	if character == nil then return end
	local md = character:getModData()
	if md then md.zomboLewdSceneCompleted = nil end
end)

---@cast ActionEvents -?


-- Incremental unhappiness when idle for sex addicts
-- u6: idle delta is time-based too (per-frame was ~2.4x faster at 144 FPS).
local idleStatClock = setmetatable({}, { __mode = "k" })
local function _onPlayerUpdate(character)
	if character:isZombie() then return end
	local now = getTimestampMs()
	local last = idleStatClock[character]
	idleStatClock[character] = now
	local dt = last and (now - last) or 0
	if not character:getModData().zomboLewdSexScene then
		if character:hasTrait(ZombolewdRegistries.Sexaddict) then
			local stats = character:getStats()
			local unhappiness = stats:get(CharacterStat.UNHAPPINESS)
			unhappiness = unhappiness + ZLCompat.frameDelta(0.0002, dt)
			stats:set(CharacterStat.UNHAPPINESS, unhappiness)
		end
	end
end

--- Hook up event listeners
Events.OnPlayerUpdate.Add(_onPlayerUpdate) 

DebugLog.log("[Zombolewd] /ApplyBasicTraits.lua/ registered")

---@diagnostic disable: unnecessary-if
---@diagnostic disable: param-type-mismatch
--- Zombie and bandits nondefeat options
-- подключение api самого мода, чтобы видеть всякое типо связывания
local ZomboLewd = require("ZomboLewd/ZomboLewd")
local ZLSexPlay = require("ZomboLewd/ZLSexPlay")
-- Теги позиций для обработки в менюшнки
local ListedPositions = { 
    "Oral",
    "Intercourse",
    "Consent",
}

local function onAskForSex(worldObjects, contextMenu, position, requester, target)
  DebugLog.log("[Zombolewd] /onAskForSex/")
  local opts = PZAPI.ModOptions:getOptions("ZomboLewdFramework")
  local Compat = _G.ZomboLewdProjectAlife
  local requesterFemale = requester:isFemale()
  local targetFemale    = target:isFemale()
  if not requesterFemale and not targetFemale then
    requester:Say(getText("IGUI_Phrase_same_sex"))
    return
  end
  local sPosition = ListedPositions[position]
  if requesterFemale and targetFemale and sPosition ~= "Consent" then
    return
  end
  print("Requester isFemale =", requesterFemale, "Target isFemale =", targetFemale)
  print("Requester isZombie =", requester:isZombie(), "Target isZombie =", target:isZombie())
  -- u3: execution re-check. The menu gate alone let stale targets through.
  local zlNpc = Compat and type(Compat.isShell) == "function" and Compat.isShell(target)
  if not zlNpc and not target:getVariableBoolean("isSubdued")
      and target:getModData().isSubdued ~= true then
    return
  end
  -- Determine number of male/female actors
  local maleCount, femaleCount
  if requesterFemale and targetFemale then
    maleCount, femaleCount = 0, 2    -- Female/female configs (f2f)
  else
    -- F/M and M/F configs have one male and one female actor.
    maleCount, femaleCount = 1, 1
  end
  local tags = { sPosition }
  if requesterFemale and targetFemale then
    tags[#tags + 1] = "f2f"
  end

  -- Fetch random sex animation
  local availableAnimations = contextMenu.Client.AnimationUtils:getAnimations(2, maleCount, femaleCount, tags)
  if not availableAnimations or #availableAnimations == 0 then return end
  local randomIndex         = ZombRand(1, #availableAnimations + 1)
  local selectedAnimation   = availableAnimations[randomIndex]
  if not selectedAnimation then return end
  -- u8 (problem 7): гейт принуждения — враждебный shell отказывает, первое
  -- связывание живого shell требует верёвку.
  if not ZLSexPlay.forcedSceneAllowed(requester, target) then return end
  local WornedItems = {}
  local dressed = false
  local function dressOnce()
      if dressed then return end
      dressed = true
      if opts and opts:getOption("box_SUndress"):getValue() then
          ZomboLewd.ClothHandler.DressUp(requester, WornedItems)
      end
  end

  local function finishTarget()
    target:setVariable("AnimInProgress", false)
    if Compat and type(Compat.endScene) == "function" then Compat.endScene(target) end
    local isShell = Compat and type(Compat.isShell) == "function" and Compat.isShell(target)
    local wasTied
    if Compat and type(Compat.wasTied) == "function" then
        wasTied = Compat.wasTied(target) == true
    else
        wasTied = target:getVariableBoolean("isSubdued")
    end
    if isShell then
        if wasTied then
            -- Связанного NPC держим лежащим; release поднял бы его обратно.
            ZomboLewd.ZombieHandler.Subdue(target)
        else
            -- Свободный NPC: сцену ему навязали, после неё отдаём обратно A-Life.
            ZomboLewd.ZombieHandler.Release(target)
        end
    elseif Compat and type(Compat.release) == "function" then
        Compat.release(target)
    end
    if isShell and ZomboLewd.ClothHandler
            and type(ZomboLewd.ClothHandler.DressUpZombie) == "function" then
        ZomboLewd.ClothHandler.DressUpZombie(target)
    end
  end

  -- u2: lease only after all refusals (was before the same-sex / animation checks).
  if Compat and type(Compat.hold) == "function" then Compat.hold(target) end

  contextMenu.Client.AnimationHandler.Play(
    worldObjects,
    { requester, target },
    selectedAnimation,
    false,
    true,
    {                    
        Update = function(action)
            if Compat and type(Compat.refresh) == "function" then Compat.refresh(target) end
        end,
        Start = function(action)                        
            target:setVariable("AnimInProgress", true)
            if opts:getOption("box_SUndress"):getValue() then
                DebugLog.log("[Zombolewd] /ZLHandleZombie.lua/ Try to undress...")                
                WornedItems = ZomboLewd.ClothHandler.Undress(requester)                
                DebugLog.log(string.format("WornedItems count: %d", #WornedItems))
            end
            -- A-Life НПС раздеваем на каждую сцену (ForceSubdue делает это только
            -- при первом связывании, а после сцены мы его одеваем обратно).
            if Compat and type(Compat.isShell) == "function" and Compat.isShell(target) then
                local zOpt = opts:getOption("Cbox_ZUndress"):getValue()
                if zOpt and zOpt ~= 1 then
                    ZomboLewd.ClothHandler.UndressZombie(target, zOpt)
                end
            end
        end,
        Stop = function(action)
            dressOnce()
            finishTarget()
        end,
        Perform = function(action)
          dressOnce()
          finishTarget()
        end
    }
  )

  if Compat and type(Compat.setSceneBump) == "function" then
    Compat.setSceneBump(target, target:getBumpType())
  end
end

--- Callback: Subdue a prone zombie
local function onSubdue(worldObjects, contextMenu, player, zombie)
  DebugLog.log("[Zombolewd] /onSubdue/")
  ZLSexPlay.subdueWithRope(player, zombie)
end

--- Helper: Check if player carries rope
local function hasRope(player)
  return ZLSexPlay.hasRope(player)
end

--- Main export: build context menu
return function(ContextMenuClass, character, clickedZombie, context, worldObjects)
  DebugLog.log("[Zombolewd] ZLHandleZombie function")
  if clickedZombie == nil then return end
  if type(clickedZombie.isDead) == "function" and clickedZombie:isDead() then return end

  local Compat = _G.ZomboLewdProjectAlife
  if Compat ~= nil and type(Compat.isCorpse) == "function" and Compat.isCorpse(clickedZombie) then return end

  local opts = PZAPI.ModOptions:getOptions("ZomboLewdFramework")
  if not opts:getOption("box_Survivor_Sex"):getValue() then
    return
  end
  -- Same-sex pair: do not build the menu (no Say() at build time, see 7.9).
  if not character:isFemale() and not clickedZombie:isFemale() then
    return
  end

  local isNpc = Compat ~= nil and type(Compat.isShell) == "function" and Compat.isShell(clickedZombie)
  local bothFemale = character:isFemale() and clickedZombie:isFemale()

  -- u3: isUseless() is set by every past scene's cleanup and survives standing
  -- up; gate on the actual tied state instead.
  if clickedZombie:getVariableBoolean("isSubdued")
      or clickedZombie:getModData().isSubdued == true or isNpc then
    local sOption = context:addOption(getText("ContextMenu_AskForSex"), worldObjects)	
    local sSexSubMenu = ISContextMenu:getNew(context)	
    context:addSubMenu(sOption, sSexSubMenu)
    for iPosition = 1, #ListedPositions do
      if not (bothFemale and ListedPositions[iPosition] ~= "Consent") then
        local text = getText(string.format("ContextMenu_AskForSex_%s", ListedPositions[iPosition]))
        local animationOption = sSexSubMenu:addOption(text, worldObjects, onAskForSex, ContextMenuClass, iPosition, character, clickedZombie)
      end
    end
  elseif clickedZombie:isProne() or clickedZombie:isKnockedDown() or clickedZombie:isCrawling() then
    if not character:hasTrait(ZombolewdRegistries.Peaceful) then
      if hasRope(character) then
          context:addOption(
          getText("ContextMenu_Subdue"),
          worldObjects,
          onSubdue,
          ContextMenuClass,
          character,
          clickedZombie
          )
      else
          context:addOption(getText("ContextMenu_Subdue_noRope"), worldObjects)
      end
    end
  else
      context:addOption(getText("ContextMenu_noSubdue"), worldObjects)
  end
end
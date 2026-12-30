local ZLSexPlay = require("ZomboLewd/ZLSexPlay")
--- Zombie and bandits nondefeat options
local ListedPositions = { --- Add more if there will be more context menu options
    "Oral",
    "Intercourse",
    "Consent",
}

-- u4: the custom-animation zombie scene body moved into
-- ZLSexPlay.playCustomWithZombie (single busy-state owner, single lifecycle,
-- dressOnce/hold-after-refusals in one place). This file stays as a thin
-- adapter: menu gates plus the exported menu builder, so external references
-- to "ZomboLewd/ContextMenu/ZLRapeZombie" keep working.

--- Callback: Rape a subdued zombie
local function onRapeZombie(worldObjects, contextMenu, position, player, clickedZombie)
  DebugLog.log("[ZomboLewd] /ZLRapeZombie.lua/onRapeZombie")
  if player == nil or clickedZombie == nil then return end
  local requesterFemale = player:isFemale()
  local targetFemale    = clickedZombie:isFemale()
  if not requesterFemale and not targetFemale then
    player:Say(getText("IGUI_Phrase_same_sex"))
    return
  end
  local sPosition = ListedPositions[position]
  if requesterFemale and targetFemale and sPosition ~= "Consent" then
    return
  end
  local Compat = _G.ZomboLewdProjectAlife
  if Compat ~= nil and type(Compat.isCorpse) == "function" and Compat.isCorpse(clickedZombie) then
    return
  end
  if type(clickedZombie.isDead) == "function" and clickedZombie:isDead() then return end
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

  ZLSexPlay.playCustomWithZombie(player, clickedZombie, selectedAnimation)
end

--- Play custom anim (debug menu): thin adapter over the shared workflow.
local function playCustomAnim(worldObjects, contextMenu, requester, target, test_anim)
  if requester == nil or target == nil then return end
  ZLSexPlay.playCustomWithZombie(requester, target, test_anim)
end

--- Main export: build context menu
return function(ContextMenuClass, character, clickedZombie, context, worldObjects)
    DebugLog.log("[ZomboLewd] ZlRapeZombie function")    
    local test_anim = "za_ontheground"
    local opts = PZAPI.ModOptions:getOptions("ZomboLewdFramework")
    if clickedZombie == nil then return end
    -- Same-sex pair: do not build the menu (no Say() at build time, see 7.9).
    if not character:isFemale() and not clickedZombie:isFemale() then
      return
    end
    local bothFemale = character:isFemale() and clickedZombie:isFemale()
    local sOption = context:addOption(getText("ContextMenu_Rape_zombie"), worldObjects)	
    local sSexSubMenu = ISContextMenu:getNew(context)	
    context:addSubMenu(sOption, sSexSubMenu)
    for iPosition = 1, #ListedPositions do
      if not (bothFemale and ListedPositions[iPosition] ~= "Consent") then
        local text = getText(string.format("ContextMenu_AskForSex_%s", ListedPositions[iPosition]))
        local animationOption = sSexSubMenu:addOption(text, worldObjects, onRapeZombie, ContextMenuClass, iPosition, character, clickedZombie)
      end
    end
    if opts:getOption("box_debug"):getValue() then
      local test_menu_text = string.format("Test %s", test_anim)
      local opt = sSexSubMenu:addOption(test_menu_text, worldObjects, playCustomAnim, ContextMenuClass, character, clickedZombie, test_anim)
    end
end

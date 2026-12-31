--- Callback: Ask for sex between two survivors
local ListedPositions = { --- Add more if there will be more context menu options
    "Oral",
    "Intercourse",
    "Consent",
}
-- подключение api самого мода, чтобы видеть всякое типо связывания
local ZomboLewd = require("ZomboLewd/ZomboLewd")

local function onAskForSex(worldObjects, contextMenu, position, requester, target)
  DebugLog.log("[ZomboLewd] /onAskForSex/")
  local WornedItems = {}
  local opts = PZAPI.ModOptions:getOptions("ZomboLewdFramework")
  local dressed = false
  local function dressOnce()
      if dressed then return end
      dressed = true
      if opts and opts:getOption("box_SUndress"):getValue() then
          ZomboLewd.ClothHandler.DressUp(requester, WornedItems)
      end
  end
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
  if not availableAnimations or #availableAnimations == 0 then
    DebugLog.log("[ZomboLewd] u9: no animations available for tags=" .. tostring(sPosition)
      .. " male=" .. tostring(maleCount) .. " female=" .. tostring(femaleCount))
    return
  end
  local randomIndex         = ZombRand(1, #availableAnimations + 1)
  local selectedAnimation   = availableAnimations[randomIndex]
  if not selectedAnimation then return end

  -- Мультиплеер: реальный удалённый игрок — сначала предложение, он соглашается.
  if contextMenu.Client.Multiplayer:isRemotePlayer(target) then
    local ok, reason = contextMenu.Client.Multiplayer:requestSex(
      requester,
      target,
      selectedAnimation.id,
      string.format("ContextMenu_AskForSex_%s", sPosition)
    )
    if not ok then
      DebugLog.log("[ZomboLewd] u10: requestSex refused: " .. tostring(reason))
      if reason == "out_of_reach" then
        HaloTextHelper.addBadText(requester, getText("IGUI_Phrase_out_of_reach"))
      end
    end
    return
  end

  -- u9: never drive a local scene on an actor this client does not own.
  if (isClient() or isServer()) and target ~= getPlayer()
     and not (type(target.isLocalPlayer) == "function" and target:isLocalPlayer()) then
    DebugLog.log("[ZomboLewd] u9: blocked local scene on a non-local actor")
    return
  end

  contextMenu.Client.AnimationHandler.Play(
    worldObjects,
    { requester, target },
    selectedAnimation,
    false,
    false,
    {                    
        Start = function(action)                        
            if opts and opts:getOption("box_SUndress")--[[@cast -?]]:getValue() then
                DebugLog.log("[Zombolewd] /ZLAskForSex.lua/ Try to undress...")                
                WornedItems = ZomboLewd.ClothHandler.Undress(requester)
            end
        end,
        Stop = function(action)
            dressOnce()
        end,
        Perform = function(action)
            dressOnce()
        end
    }
  )
end

--- Play custom anim
local function playCustomAnim(worldObjects, contextMenu, requester, target, test_anim)
  local opts = PZAPI.ModOptions:getOptions("ZomboLewdFramework")
  local WornedItems = {}
  local dressed = false
  local function dressOnce()
      if dressed then return end
      dressed = true
      if opts and opts:getOption("box_SUndress"):getValue() then
          ZomboLewd.ClothHandler.DressUp(requester, WornedItems)
      end
  end
  --local AnimfFileBuffer=getModFileReader("ZomboLewdFramework","Debug_Sex_Anim.txt",true)
  --local Anim_name=AnimfFileBuffer:readLine()
  --AnimfFileBuffer:close()
  --public static BufferedReader getModFileReader(String modId, String filename, boolean createIfNull)
  -- u10: debug-строка не обходит согласие удалённого игрока
  if contextMenu.Client.Multiplayer:isRemotePlayer(target) then
    contextMenu.Client.Multiplayer:requestSex(requester, target, test_anim, "ContextMenu_AskForSex_Consent")
    return
  end
  local anim_to_play = contextMenu.Client.AnimationUtils:getCurrentAnimation(test_anim)
  contextMenu.Client.AnimationHandler.Play(
    worldObjects,
    { requester, target },
    anim_to_play,
    false,
    false,
    {                    
        Start = function(action)                        
            if opts:getOption("box_SUndress"):getValue() then
                DebugLog.log("[Zombolewd] /ZLAskForSex.lua/ Try to undress...")                
                WornedItems = ZomboLewd.ClothHandler.Undress(requester)
            end
        end,
        Stop = function(action)
            dressOnce()
        end,
        Perform = function(action)
            dressOnce()
        end
    }
  )
end

--- Main export: build context menu
return function(ContextMenuClass, character, clickedPlr, context, worldObjects)  
  DebugLog.log("[ZomboLewd] ZLAskForSex function")

  local test_anim = "Consent_Missionary"
  local opts = PZAPI.ModOptions:getOptions("ZomboLewdFramework") 
  
  if not opts:getOption("box_Survivor_Sex"):getValue() then
    return
  end
  -- Same-sex pair: do not build the menu (no Say() at build time, see 7.9).
  if not character:isFemale() and not clickedPlr:isFemale() then
    return
  end

  local bothFemale = character:isFemale() and clickedPlr:isFemale()
  local sOption = context:addOption(getText("ContextMenu_AskForSex"), worldObjects)	
  local sSexSubMenu = ISContextMenu:getNew(context)	
  context:addSubMenu(sOption, sSexSubMenu)
  for iPosition = 1, #ListedPositions do
    -- Female/female pairs only get the slow/consent scene.
    if not (bothFemale and ListedPositions[iPosition] ~= "Consent") then
      local text = getText(string.format("ContextMenu_AskForSex_%s", ListedPositions[iPosition]))
      local animationOption = sSexSubMenu:addOption(text, worldObjects, onAskForSex, ContextMenuClass, iPosition, character, clickedPlr)
    end
  end
  if opts:getOption("box_debug"):getValue() then
    local test_menu_text = string.format("Тестировать %s", test_anim)
    local opt = sSexSubMenu:addOption(test_menu_text, worldObjects, playCustomAnim, ContextMenuClass, character, clickedPlr, test_anim)
  end
end
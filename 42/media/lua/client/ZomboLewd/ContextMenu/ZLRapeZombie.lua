local activeSexScenes = {}
--- Zombie and bandits nondefeat options
local ListedPositions = { --- Add more if there will be more context menu options
    "Oral",
    "Intercourse",
    "Consent",
}
-- подключение api самого мода, чтобы видеть всякое типо связывания
local ZomboLewd = require("ZomboLewd/ZomboLewd")

-- После анимации связанный зомби может сместиться. Обновляем его сохранённую метку
-- (квадрат + внешность), иначе при загрузке он не найдётся по старой позиции.
local function updateSubduedMarker(z)
  if z and ZomboLewd and ZomboLewd.ZombieHandler and ZomboLewd.ZombieHandler.UpdateSubdued then
    ZomboLewd.ZombieHandler.UpdateSubdued(z)
  end
end
--- Callback: Rape a subdued zombie
local function onRapeZombie(worldObjects, contextMenu, position, player, clickedZombie)
  DebugLog.log("[ZomboLewd] /ZLRapeZombie.lua/onRapeZombie")
  local opts = PZAPI.ModOptions:getOptions("ZomboLewdFramework")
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
  local WornedItems = {}
  -- Ensure zombie is ground-level and clear any previous states
  clickedZombie:setAlwaysKnockedDown(false)
  clickedZombie:setKnockedDown(false)
  clickedZombie:update()
  clickedZombie:getEmitter():stopAll()
  print("anim type =", sPosition)
  print("player isFemale =", requesterFemale, "clickedZombie isFemale =", targetFemale)
  print("clickedZombie isZombie =", clickedZombie:isZombie(), "clickedZombie isZombie =", clickedZombie:isZombie())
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

  local Compat = _G.ZomboLewdProjectAlife
  local isNpc = Compat ~= nil and type(Compat.isShell) == "function" and Compat.isShell(clickedZombie)
  -- Project A-Life NPC: reserve its animation so our scene is not overwritten
  if Compat and type(Compat.hold) == "function" then Compat.hold(clickedZombie) end

  local function cleanup(player, clickedZombie)
      activeSexScenes[player] = nil
      clickedZombie:setVariable("AnimInProgress", false)
      if Compat and type(Compat.endScene) == "function" then Compat.endScene(clickedZombie) end
      local wasTied
      if Compat and type(Compat.wasTied) == "function" then
          wasTied = Compat.wasTied(clickedZombie) == true
      else
          wasTied = clickedZombie:getVariableBoolean("isSubdued")
      end
      if isNpc then
          if wasTied then
              -- Связанного NPC держим лежащим; release поднял бы его обратно.
              ZomboLewd.ZombieHandler.Subdue(clickedZombie)
          else
              -- Свободный NPC: после сцены отдаём обратно A-Life, чтобы он
              -- продолжил жить, а не стоял на месте.
              ZomboLewd.ZombieHandler.Release(clickedZombie)
          end
      else
          clickedZombie:setUseless(true)
          clickedZombie:setAlwaysKnockedDown(true)
          -- не превращаем NPC в "труп"
          clickedZombie:setForceFakeDead(true)
      end
      -- A-Life НПС — живой человек: возвращаем одежду, снятую при Subdue
      if isNpc and ZomboLewd.ClothHandler
              and type(ZomboLewd.ClothHandler.DressUpZombie) == "function" then
          ZomboLewd.ClothHandler.DressUpZombie(clickedZombie)
      end
      updateSubduedMarker(clickedZombie)
  end

  -- Play with lifecycle callbacks
  contextMenu.Client.AnimationHandler.Play(
      nil,
      { player, clickedZombie },
      selectedAnimation,
      true,
      true,
      {
      Update = function(action)
        if Compat and type(Compat.refresh) == "function" then Compat.refresh(clickedZombie) end
        if activeSexScenes[player] then
            activeSexScenes[player].timeOut = 0
            activeSexScenes[player].action  = action
        end
      end,
      WaitToStart = function(action)
        action.timeOut = (action.timeOut or 0) + 1
        if action.timeOut > 250 then
        action:forceStop()
        DebugLog.log("Force-stopping action due to timeout")
        end
      end,
      Start = function(action)
        activeSexScenes[player] = { target = clickedZombie, timeOut = 0, action = action }
        clickedZombie:setVariable("AnimInProgress", true)
        if opts:getOption("box_SUndress"):getValue() then
          DebugLog.log("[Zombolewd] /ZLRapeZombie.lua/ Try to undress...")                
          WornedItems = ZomboLewd.ClothHandler.Undress(player)
          DebugLog.log(string.format("WornedItems count: %d", #WornedItems))
        end
        -- A-Life НПС раздеваем на каждую сцену (после сцены одеваем обратно).
        if isNpc then
          local zOpt = opts:getOption("Cbox_ZUndress"):getValue()
          if zOpt and zOpt ~= 1 then
            ZomboLewd.ClothHandler.UndressZombie(clickedZombie, zOpt)
          end
        end
      end,
      Stop = function(action)
        DebugLog.log("Rape zombie stopped")
        cleanup(player, clickedZombie)        
      end,
      Perform = function(action)
        DebugLog.log("Rape zombie performed")
        if opts:getOption("box_SUndress"):getValue() then
          DebugLog.log("[Zombolewd] /ZLRapeZombie.lua/ Try to dressup...")     
          ZomboLewd.ClothHandler.DressUp(player,WornedItems) 
        end                
        cleanup(player, clickedZombie)      
      end
      }
  )

  if Compat and type(Compat.setSceneBump) == "function" then
    Compat.setSceneBump(clickedZombie, clickedZombie:getBumpType())
  end
end

--- Play custom anim
local function playCustomAnim(worldObjects, contextMenu, requester, target, test_anim)
  local opts = PZAPI.ModOptions:getOptions("ZomboLewdFramework")
  local WornedItems = {}
  --local AnimfFileBuffer=getModFileReader("ZomboLewdFramework","Debug_Sex_Anim.txt",true)
  --local Anim_name=AnimfFileBuffer:readLine()
  --AnimfFileBuffer:close()
  --public static BufferedReader getModFileReader(String modId, String filename, boolean createIfNull)  
  local anim_to_play = contextMenu.Client.AnimationUtils:getCurrentAnimation(test_anim)
  --Ensure zombie is ground-level and clear any previous states
  local function custom_cleanup(player, clickedZombie)
    activeSexScenes[player] = nil
    clickedZombie:setUseless(true)
    clickedZombie:setAlwaysKnockedDown(true)
    clickedZombie:setForceFakeDead(true)
    clickedZombie:setVariable("AnimInProgress", false)
    updateSubduedMarker(clickedZombie)
  end
  target:setAlwaysKnockedDown(false)
  target:setKnockedDown(false)
  target:update()
  target:getEmitter():stopAll()
  contextMenu.Client.AnimationHandler.Play(
    worldObjects,
    { requester, target },
    anim_to_play,
    true,
    true,
    {                    
        Start = function(action)                        
          target:setVariable("AnimInProgress", true)
            if opts:getOption("box_SUndress"):getValue() then
                DebugLog.log("[Zombolewd] /ZLAskForSex.lua/ Try to undress...")                
                WornedItems = ZomboLewd.ClothHandler.Undress(requester)
            end
        end,
        Stop = function(action)
          DebugLog.log("Rape zombie stopped")
          custom_cleanup(requester, target)        
        end,
        Perform = function(action)
            if opts:getOption("box_SUndress"):getValue() then
                DebugLog.log("[Zombolewd] /ZLAskForSex.lua/ Try to dressup...")     
                ZomboLewd.ClothHandler.DressUp(requester,WornedItems) 
            end    
            custom_cleanup(requester, target)
        end
    }
  )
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
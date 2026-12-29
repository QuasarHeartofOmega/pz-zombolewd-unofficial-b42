---@diagnostic disable: unnecessary-if
-- Require core UI modules with consistent syntax
local ISContextMenu            = require("ISUI/ISContextMenu")
local ISToolTip                = require("ISUI/ISToolTip")
local ISWorldObjectContextMenu = require("ISUI/ISWorldObjectContextMenu")

local ContextMenu = {}

local CONTEXT_MENU_MODULES = {
  "ZLMasturbation",
  "ZLDebugMenu",
  "ZLAskForSex",
  "ZLHandleZombie",
  "ZLRapeZombie",
  "ZLNecroCorpse"
}

--- A corpse must never be selectable. A-Life can keep its shell alive-looking
--- (ProjectALifeUID / fake-dead / grapple corpse) even though it is a body.
local function isDeadOrCorpse(obj)
  if obj == nil then return true end
  if type(obj.isDead) == "function" and obj:isDead() then return true end
  local Compat = _G.ZomboLewdProjectAlife
  if Compat ~= nil and type(Compat.isCorpse) == "function" and Compat.isCorpse(obj) then
    return true
  end
  return false
end

--- Small helper: insert once
local function insertOnce(tbl, value)
  for i = 1, #tbl do
    if tbl[i] == value then return end
  end
  table.insert(tbl, value)
end

--- Normalize the worldobjects list handed by the vanilla context menu.
-- Depending on the build it can contain raw IsoObjects or tables like
-- { object = <IsoObject>, sprite = ..., props = ... }.
-- @param worldObjects list from OnPreFillWorldObjectContextMenu
-- @return list of IsoObjects and a list of IsoGridSquares
local function unpackWorldObjects(worldObjects)
  local objects = {}
  local squares = {}
  local seen = {}
  for _, raw in ipairs(worldObjects or {}) do
    local obj = raw
    if type(raw) == "table" then
      obj = raw.object or (raw.square and (raw.square:getZombie() or raw.square)) or raw
    end

    if obj and not seen[obj] then
      seen[obj] = true
      if instanceof(obj, "IsoGridSquare") then
        insertOnce(squares, obj)
      elseif obj.getSquare then
        table.insert(objects, obj)
        local sq = obj:getSquare()
        if sq then insertOnce(squares, sq) end
      end
    end
  end
  return objects, squares
end

--- Expand the square list with the 8 neighbours. Used so a click that
-- slightly misses a (possibly lying) zombie still finds it.
local function expandWithNeighbours(squares)
  local result = {}
  local seen = {}
  local function add(sq)
    if sq and not seen[sq] then
      seen[sq] = true
      table.insert(result, sq)
    end
  end
  for _, sq in ipairs(squares) do
    add(sq)
    local x, y, z = sq:getX(), sq:getY(), sq:getZ()
    for nx = x - 1, x + 1 do
      for ny = y - 1, y + 1 do
        if nx ~= x or ny ~= y then
          add(getCell():getGridSquare(nx, ny, z))
        end
      end
    end
  end
  return result
end

--- Find a zombie who stands (or lies) on the given square.
local function zombieOnSquare(square)
  if not square then return nil end
  local z = square:getZombie()
  if z and not isDeadOrCorpse(z) then return z end

  -- Fall back to the moving objects list (players + zombies are IsoMovingObjects)
  local mobiles = square:getMovingObjects()
  if mobiles then
    for i = 0, mobiles:size() - 1 do
      local o = mobiles:get(i)
      if instanceof(o, "IsoZombie") and not isDeadOrCorpse(o) then
        return o
      end
    end
  end
  return nil
end

--- Find a remote (non-local) player standing on the given square.
local function remotePlayerOnSquare(square, localPlayer)
  if not square then return nil end
  local p = square:getPlayer()
  if p and p ~= localPlayer then return p end

  local mobiles = square:getMovingObjects()
  if mobiles then
    for i = 0, mobiles:size() - 1 do
      local o = mobiles:get(i)
      if instanceof(o, "IsoPlayer") and o ~= localPlayer then
        return o
      end
    end
  end
  return nil
end

--- Manhattan distance between two grid squares (used to rank candidates).
local function squareDist(a, b)
  if not a or not b then return 99999 end
  return math.abs(a:getX() - b:getX()) + math.abs(a:getY() - b:getY())
end

--- Robustly resolve what the player clicked on.
-- Returns: clickedSquare, clickedZombie, clickedPlayer
local function resolveContext(worldObjects, localPlayer)
  local objects, squares = unpackWorldObjects(worldObjects)

  -- Direct hits: the click actually selected a zombie or a remote player object.
  for _, obj in ipairs(objects) do
    if instanceof(obj, "IsoZombie") and not isDeadOrCorpse(obj) then
      return obj:getSquare(), obj, nil
    end
  end
  for _, obj in ipairs(objects) do
    if instanceof(obj, "IsoPlayer") and obj ~= localPlayer then
      return obj:getSquare(), nil, obj
    end
  end

  -- If the click picked an empty spot, fall back to the local player's square
  -- (e.g. when right-clicking exactly under a living model).
  if #squares == 0 then
    local sq = localPlayer and localPlayer:getSquare()
    if sq then insertOnce(squares, sq) end
  end

  -- Expand and scan for zombies / players (with neighbours so clicks that
  -- barely miss a prone zombie still work).
  local zones = expandWithNeighbours(squares)
  local best = { zombie = nil, player = nil, zombieDist = 99999, playerDist = 99999 }
  for _, sq in ipairs(zones) do
    local z = zombieOnSquare(sq)
    if z then
      local d = squareDist(sq, squares[1])
      if d < best.zombieDist then
        best.zombie = z
        best.zombieDist = d
      end
    end
    local p = remotePlayerOnSquare(sq, localPlayer)
    if p then
      local d = squareDist(sq, squares[1])
      if d < best.playerDist then
        best.player = p
        best.playerDist = d
      end
    end
  end

  local clickedSquare = squares[1]
  if best.zombie then
    clickedSquare = best.zombie:getSquare() or clickedSquare
  elseif best.player then
    clickedSquare = best.player:getSquare() or clickedSquare
  end
  return clickedSquare, best.zombie, best.player
end

--- Check whether an object is a corpse-like target usable for necrophilia:
-- a dead body (IsoDeadBody, non-animal) or a dead/fake-dead/A-Life-corpse zombie.
local function isCorpseTarget(obj)
  if obj == nil then return false end
  if instanceof(obj, "IsoDeadBody") then
    if type(obj.isAnimal) == "function" and obj:isAnimal() then return false end
    return true
  end
  if instanceof(obj, "IsoZombie") then
    if type(obj.isFakeDead) == "function" and obj:isFakeDead() then return true end
    return isDeadOrCorpse(obj)
  end
  return false
end

--- Find the corpse the player right-clicked (or one nearby).
local function findCorpseTarget(worldObjects, squares, localPlayer)
  -- 1. Exact pick under the cursor (same call the vanilla menu uses).
  local picker = IsoObjectPicker and IsoObjectPicker.Instance
  if picker and type(picker.PickCorpse) == "function" then
    local ok, picked = pcall(picker.PickCorpse, picker, getMouseX(), getMouseY())
    if ok and isCorpseTarget(picked) then return picked end
  end

  -- 2. Direct object hit from worldObjects.
  local objects = unpackWorldObjects(worldObjects)
  for _, obj in ipairs(objects) do
    if isCorpseTarget(obj) then return obj end
  end

  -- 3. Scan the clicked square and its neighbours, nearest first.
  local zones = expandWithNeighbours(squares)
  local origin = squares[1] or (localPlayer and localPlayer:getSquare())
  local best, bestDist = nil, 99999
  local function consider(c)
    if not isCorpseTarget(c) then return end
    local sq = c:getSquare() or origin
    local d = squareDist(sq, origin)
    if d < bestDist then
      best, bestDist = c, d
    end
  end
  for _, sq in ipairs(zones) do
    local dead = sq:getDeadBody()
    if dead then consider(dead) end
    local deadList = sq:getDeadBodys()
    if deadList then
      for i = 0, deadList:size() - 1 do consider(deadList:get(i)) end
    end
    local static = sq:getStaticMovingObjects()
    if static then
      for i = 0, static:size() - 1 do
        local o = static:get(i)
        if instanceof(o, "IsoDeadBody") then consider(o) end
      end
    end
    local z = sq:getZombie()
    if z then consider(z) end
    local mobiles = sq:getMovingObjects()
    if mobiles then
      for i = 0, mobiles:size() - 1 do
        local o = mobiles:get(i)
        if instanceof(o, "IsoZombie") then consider(o) end
      end
    end
  end
  return best
end

function ContextMenu._createContextMenu(playerIndex, context, worldObjects, isTest)
  local modOptions = PZAPI.ModOptions:getOptions("ZomboLewdFramework")

  -- Testing branch: short-circuit if in test mode
  if isTest then
    if ISWorldObjectContextMenu.Test then
      return true
    end
    return ISWorldObjectContextMenu.setTest()
  end

  local character = getSpecificPlayer(playerIndex)
  -- Abort if player is asleep or in a vehicle
  if character:isAsleep() or character:getVehicle() then
    return
  end

  -- Lazy-load context menu modules once
  if not ContextMenu.Modules then
    ContextMenu.Modules = {}
    for _, moduleName in ipairs(CONTEXT_MENU_MODULES) do
      local modulePath = "ZomboLewd/ContextMenu/" .. moduleName
      table.insert(ContextMenu.Modules, require(modulePath))
    end
  end

  -- Robustly identify what was actually clicked on
  local square, clickedZombie, clickedPlayer = resolveContext(worldObjects, character)
  if not square then return end

  -- Necrophiliac: allow using corpses (dead bodies / fake-dead zombies).
  if character:hasTrait(ZombolewdRegistries.Necrophiliac) then
    local _, squares = unpackWorldObjects(worldObjects)
    if #squares == 0 then insertOnce(squares, square) end
    -- A corpse directly under the cursor wins over a living zombie that was
    -- merely found on a neighbouring square.
    local corpse = nil
    local picker = IsoObjectPicker and IsoObjectPicker.Instance
    if picker and type(picker.PickCorpse) == "function" then
      local ok, picked = pcall(picker.PickCorpse, picker, getMouseX(), getMouseY())
      if ok and isCorpseTarget(picked) then corpse = picked end
    end
    if not corpse and not clickedZombie and not clickedPlayer then
      corpse = findCorpseTarget(worldObjects, squares, character)
    end
    if corpse then
      ContextMenu.Modules[6](ContextMenu, character, corpse, context, worldObjects)
      return
    end
  end

  -- Dispatch to the appropriate module based on context

  if clickedZombie then
    if clickedZombie:getVariableBoolean("isSubdued") then
      ContextMenu.Modules[5](ContextMenu, character, clickedZombie, context, worldObjects)
    else
      ContextMenu.Modules[4](ContextMenu, character, clickedZombie, context, worldObjects)
    end  

  elseif clickedPlayer then
      ContextMenu.Modules[3](ContextMenu, character, clickedPlayer, context, worldObjects)

  else
    local tempClickedPlayer = square:getPlayer()
    if tempClickedPlayer and tempClickedPlayer:isLocalPlayer() then
      ContextMenu.Modules[1](ContextMenu, character, context, worldObjects)
    elseif modOptions:getOption("box_debug"):getValue() then
      ContextMenu.Modules[2](ContextMenu, character, context, worldObjects)
    end
  end
end

-- Register event handler
Events.OnPreFillWorldObjectContextMenu.Add(ContextMenu._createContextMenu)

return ContextMenu
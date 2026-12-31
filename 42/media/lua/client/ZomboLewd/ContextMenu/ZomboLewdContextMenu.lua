---@diagnostic disable: unnecessary-if
-- Require core UI modules with consistent syntax
local ISContextMenu            = require("ISUI/ISContextMenu")
local ISToolTip                = require("ISUI/ISToolTip")
local ISWorldObjectContextMenu = require("ISUI/ISWorldObjectContextMenu")
local ZLCompat                 = require("ZomboLewd/ZLCompat")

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

--- Collect every living zombie that stands (or lies) on the given square.
-- u4: the old helper returned the FIRST zombie it met, which is arbitrary when
-- several share a square; callers rank the candidates by distance instead.
local function zombiesOnSquare(square)
  local result, seen = {}, {}
  if not square then return result end
  local function add(z)
    if z ~= nil and not seen[z] and instanceof(z, "IsoZombie") and not isDeadOrCorpse(z) then
      seen[z] = true
      table.insert(result, z)
    end
  end
  local z = square:getZombie()
  if z then add(z) end

  -- Fall back to the moving objects list (players + zombies are IsoMovingObjects)
  local mobiles = square:getMovingObjects()
  if mobiles then
    for i = 0, mobiles:size() - 1 do
      local o = mobiles:get(i)
      if instanceof(o, "IsoZombie") then add(o) end
    end
  end
  return result
end

-- u9: B42 IsoAnimal derives from IsoPlayer; never treat an animal as a player.
local function notAnimal(o)
  return not (type(o.isAnimal) == "function" and o:isAnimal())
end

--- Find a remote (non-local) player standing on the given square.
local function remotePlayerOnSquare(square, localPlayer)
  if not square then return nil end
  local p = square:getPlayer()
  if p and p ~= localPlayer and notAnimal(p) then return p end

  local mobiles = square:getMovingObjects()
  if mobiles then
    for i = 0, mobiles:size() - 1 do
      local o = mobiles:get(i)
      if instanceof(o, "IsoPlayer") and o ~= localPlayer and notAnimal(o) then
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

--- World coordinates (tile-space, float) of the mouse cursor, or nil when the
-- conversion is unavailable on this build. Used as the click point for the
-- nearest-zombie pick.
local function clickWorldPoint(z)
  if type(getMouseX) ~= "function" or type(getMouseY) ~= "function" then return nil end
  local conversion = ISCoordConversion
  if conversion == nil then
    local okReq, mod = pcall(require, "ISUI/ISCoordConversion")
    if okReq then conversion = mod end
  end
  if type(conversion) ~= "table" or type(conversion.ToWorld) ~= "function" then return nil end
  local ok, wx, wy = pcall(function() return conversion.ToWorld(getMouseX(), getMouseY(), z or 0) end)
  if ok and type(wx) == "number" and type(wy) == "number" then return wx, wy end
  return nil
end

--- Center of the square the player is facing (falls back to the player's own
-- square center when the facing API is unavailable).
local function facingSquareCenter(player)
  if player == nil or type(player.getSquare) ~= "function" then return nil end
  local ok, sq = pcall(player.getSquare, player)
  if not ok or sq == nil then return nil end
  local sx, sy = sq:getX(), sq:getY()
  local fx, fy = sx, sy
  -- u7: B42 IsoDirections exposes dx()/dy() (getDirectionVector does not exist;
  -- the u4 call targeted a nonexistent API and always fell through).
  if type(player.getDir) == "function" and type(IsoDirections) == "table" then
    local okDir, dir = pcall(player.getDir, player)
    if okDir and dir ~= nil and type(dir.dx) == "function" and type(dir.dy) == "function" then
      local okVec, dx, dy = pcall(function() return dir:dx(), dir:dy() end)
      if okVec and type(dx) == "number" and type(dy) == "number" then
        fx, fy = sx + dx, sy + dy
      end
    end
  end
  return fx + 0.5, fy + 0.5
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
    if instanceof(obj, "IsoPlayer") and obj ~= localPlayer and notAnimal(obj) then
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

  -- u7: the clicked square is the PRIMARY source (the original behavior): any
  -- living zombie on squares[1] wins no matter where on its body the click
  -- landed — a prone body is longer than the old 0.5 pick radius, so clicks on
  -- its feet used to miss. pickNear survives only as a crowd/near-miss fallback
  -- over the expanded zones (1.5 tiles); distance-first + id tie-break kept.
  local clickX, clickY = clickWorldPoint(squares[1] and squares[1]:getZ() or 0)
  if clickX == nil then clickX, clickY = facingSquareCenter(localPlayer) end
  local function candidateFor(z)
    local zx, zy = z:getX(), z:getY()
    if type(zx) ~= "number" or type(zy) ~= "number" then return nil end
    local id = nil
    if type(z.getOnlineID) == "function" then
      local okId, onlineId = pcall(z.getOnlineID, z)
      if okId then id = onlineId end
    end
    return { x = zx, y = zy, id = id, zombie = z }
  end
  local primary = {}
  for _, z in ipairs(zombiesOnSquare(squares[1])) do
    local c = candidateFor(z)
    if c then table.insert(primary, c) end
  end
  local bestZombie = nil
  if #primary > 0 then
    -- Rank the clicked-square zombies by click distance (no radius gate).
    if clickX ~= nil and clickY ~= nil then
      local picked = ZLCompat.pickNear(primary, clickX, clickY, math.huge)
      if picked then bestZombie = picked.zombie end
    end
    if bestZombie == nil then
      -- No click point: deterministic lowest-online-id pick.
      local bestId = math.huge
      for _, c in ipairs(primary) do
        local id = tonumber(c.id) or math.huge
        if id < bestId then bestId, bestZombie = id, c.zombie end
      end
    end
  end
  if bestZombie == nil and clickX ~= nil and clickY ~= nil then
    local zombieCandidates = {}
    for _, sq in ipairs(zones) do
      for _, z in ipairs(zombiesOnSquare(sq)) do
        local c = candidateFor(z)
        if c then table.insert(zombieCandidates, c) end
      end
    end
    local picked = ZLCompat.pickNear(zombieCandidates, clickX, clickY, 1.5)
    if picked then bestZombie = picked.zombie end
  end

  -- Remote players keep their square ranking (not part of this defect).
  local bestPlayer, bestPlayerDist = nil, 99999
  for _, sq in ipairs(zones) do
    local p = remotePlayerOnSquare(sq, localPlayer)
    if p then
      local d = squareDist(sq, squares[1])
      if d < bestPlayerDist then
        bestPlayer = p
        bestPlayerDist = d
      end
    end
  end

  local clickedSquare = squares[1]
  if bestZombie then
    clickedSquare = bestZombie:getSquare() or clickedSquare
  elseif bestPlayer then
    clickedSquare = bestPlayer:getSquare() or clickedSquare
  end
  return clickedSquare, bestZombie, bestPlayer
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
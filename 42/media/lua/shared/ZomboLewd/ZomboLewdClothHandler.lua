---@diagnostic disable: unnecessary-if, param-type-mismatch
-- ClothHandler: операции с одеждой
-- PantsLocation проверяется по аналогу из файла projectzomboid/media/scripts/generated/items/clothing.txt
local ClothHandler = {
    PantsLocation = {"base:pants","base:shortpants","base:pants_skinny","base:shortsshort","base:underwear","base:underwearbottom","base:fullsuit"},
    RemovedPants = {}
}

local function _isPantsLocation(loc_name)
    for _, PantLocation in ipairs(ClothHandler.PantsLocation) do
        if PantLocation == loc_name then return true end
    end
    return false
end

-- Живой зомби/НПС рисует одежду из itemVisuals, а не из wornItems. Чтобы после
-- сцены вернуть одежду A-Life НПС, снимаем снимок визуалов ДО раздевания и
-- восстанавливаем его по окончании. Формат записи:
-- type;clothingItemName;textureChoice;baseTexture;hue;r,g,b;decal
local function _split(str, sep)
    local out = {}
    if str == nil or str == "" then return out end
    for part in string.gmatch(str .. sep, "(.-)" .. sep) do
        out[#out + 1] = part
    end
    return out
end

-- B42: read-only снимок визуалов (1-арг перегрузка есть и у IsoDeadBody).
local function _serializeVisuals(character)
    local ivs = ItemVisuals:new(); character:getItemVisuals(ivs)
    local records = {}
    if ivs then
        for i = 0, ivs:size() - 1 do
            local iv = ivs:get(i)
            local t = iv and iv:getItemType()
            if t then
                local hue = iv:getHue()
                if not (hue >= -1 and hue <= 1) then hue = "" end
                local tint = iv:getTint()
                local tintStr = ""
                if tint then
                    tintStr = string.format("%f,%f,%f",
                        tint:getRedFloat(), tint:getGreenFloat(), tint:getBlueFloat())
                end
                local decal = ""
                local ci = iv:getClothingItem()
                if ci then decal = iv:getDecal(ci) or "" end
                records[#records + 1] = table.concat({
                    t,
                    iv:getClothingItemName() or "",
                    tostring(iv:getTextureChoice()),
                    tostring(iv:getBaseTexture()),
                    tostring(hue),
                    tintStr,
                    decal,
                }, ";")
            end
        end
    end
    return table.concat(records, "|")
end

-- Общий хелпер: переодевает СУЩЕСТВУЮЩИЕ предметы инвентаря в пустые слоты
-- по визуалам. Никаких setFromItemVisuals — предметы не создаются, дублей
-- («container already has id») нет, лут не теряется.
function ClothHandler.SyncWornFromVisuals(character, ivs)
    local worn = character:getWornItems()
    if not worn then return end
    local inv = type(character.getInventory) == "function" and character:getInventory() or nil
    for i = 0, ivs:size() - 1 do
        local iv = ivs:get(i)
        local t = iv and iv:getItemType()
        local si = iv and iv:getScriptItem()
        local loc = si and si:getBodyLocation()
        if t and loc and worn:getItem(loc) == nil then
            local found = nil
            if inv then
                local items = inv:getItems()
                for j = 0, items:size() - 1 do
                    local it = items:get(j)
                    if it and it:getFullType() == t then found = it; break end
                end
            end
            if found then worn:setItem(loc, found) end
        end
    end
end

local function _restoreVisuals(character, data)
    if not data or data == "" or not ItemVisual then return false end
    local ivs = character:getItemVisuals()
    if not ivs then return false end
    ivs:clear()
    for record in string.gmatch(data .. "|", "(.-)|") do
        if record ~= "" then
            local f = _split(record, ";")
            local t = f[1]
            if t and t ~= "" then
                local iv = ItemVisual.new()
                iv:setItemType(t)
                if f[2] and f[2] ~= "" then iv:setClothingItemName(f[2]) end
                local tc = tonumber(f[3]); if tc then iv:setTextureChoice(tc) end
                local bt = tonumber(f[4]); if bt then iv:setBaseTexture(bt) end
                local hue = tonumber(f[5]); if hue then iv:setHue(hue) end
                if f[6] and f[6] ~= "" and ImmutableColor then
                    local rgb = _split(f[6], ",")
                    local r, g, b = tonumber(rgb[1]), tonumber(rgb[2]), tonumber(rgb[3])
                    if r and g and b then iv:setTint(ImmutableColor.new(r, g, b)) end
                end
                if f[7] and f[7] ~= "" then iv:setDecal(f[7]) end
                ivs:add(iv)
            end
        end
    end
    ClothHandler.SyncWornFromVisuals(character, ivs)
    return true
end

--- Запомнить одежду зомби перед раздеванием (только первый раз, чтобы не
-- перезаписать исходный вид уже раздетым состоянием).
function ClothHandler.SnapshotZombieClothes(Zombie)
    if not Zombie or type(Zombie.getModData) ~= "function" then return end
    local md = Zombie:getModData()
    if type(md) ~= "table" or md.zomboLewdClothes ~= nil then return end
    md.zomboLewdClothes = _serializeVisuals(Zombie)
end

--- Вернуть зомби/НПС одежду, снятую при раздевании.
function ClothHandler.DressUpZombie(Zombie)
    if not Zombie or type(Zombie.getModData) ~= "function" then return false end
    local md = Zombie:getModData()
    if type(md) ~= "table" or md.zomboLewdClothes == nil then return false end
    -- u3: dead targets must not be re-dressed; drop the stale snapshot too.
    if type(Zombie.isDead) == "function" and Zombie:isDead() then
        md.zomboLewdClothes = nil
        return false
    end
    if md.ProjectALifeCorpseOf ~= nil then
        md.zomboLewdClothes = nil
        return false
    end
    local data = md.zomboLewdClothes
    md.zomboLewdClothes = nil
    local ok = _restoreVisuals(Zombie, data)
    if ok then
        Zombie:resetModel()
        if Zombie.resetModelNextFrame then Zombie:resetModelNextFrame() end
        -- The engine rebuilds the body visuals from worn items here, which can
        -- drop the dynamically-added penis visual. Ask ZlPenisHandler to rebuild
        -- it directly: firing OnClothingUpdated with a zombie crashes vanilla
        -- handlers (they expect an IsoPlayer).
        if type(ZomboLewdPenisClothingUpdated) == "function" then
            pcall(ZomboLewdPenisClothingUpdated, Zombie)
        end
    end
    return ok
end

local function _isAlifeShell(Zombie)
    local md = Zombie:getModData()
    return type(md) == "table" and (md.ProjectALifeOwned == true or type(md.ProjectALifeUID) == "string")
end

function ClothHandler.UndressZombie(Zombie,ZUndress_option)
    DebugLog.log("[Zombolewd] /ZomboLewdClothHandler/ClothHandler.UndressZombie")
    --Вариант 1 - не раздевать зомби вообще, прерываем функцию
    if ZUndress_option == 1 then
        return
    end
    -- A-Life НПС — живой человек: запоминаем одежду, чтобы вернуть её после сцены.
    if _isAlifeShell(Zombie) then
        ClothHandler.SnapshotZombieClothes(Zombie)
    end
    --Вариант 3 - раздевать полностью, вариант 2 - частично
    if ZUndress_option == 3 then
        DebugLog.log("Undressing full...")
        -- B42: одежда зомби — реальные предметы; чистим только слоты и визуал,
        -- инвентарь (лут) НЕ трогаем.
        if not isClient() then
            local worn = Zombie:getWornItems()
            if worn then
                for i = worn:size() - 1, 0, -1 do
                    local wi = worn:get(i)
                    local item = wi and wi:getItem()
                    if item then worn:remove(item) end
                end
            end
        end
        local ivs = Zombie:getItemVisuals()
        if ivs then ivs:clear() end
    elseif ZUndress_option == 2 then
        DebugLog.log("Undressing partially...")
        --Одежда живого зомби рисуется из itemVisuals (isUsingWornItems()==false),
        --а не из wornItems, поэтому снимаем визуалы напрямую по body location.
        local itemVisuals = Zombie:getItemVisuals()
        if itemVisuals then
            local kept = {}
            for i = 0, itemVisuals:size() - 1 do
                local itemVisual = itemVisuals:get(i)
                local item_script = itemVisual and itemVisual:getScriptItem() --[[@as Item]]
                local location = item_script and item_script:getBodyLocation()
                if not (location and _isPantsLocation(location:toString())) then
                    kept[#kept + 1] = itemVisual
                end
            end
            if #kept ~= itemVisuals:size() then
                itemVisuals:clear()
                for _, itemVisual in ipairs(kept) do
                    itemVisuals:add(itemVisual)
                end
            end
        end
        --Синхронизируем wornItems (нужно для трупа и сохранения).
        --MP: инвентарь/wornItems авторитетны на сервере — клиент меняет только визуал.
        if not isClient() then
            local ZombieClothes = Zombie:getWornItems()
            if ZombieClothes then
                for i = ZombieClothes:size() - 1, 0, -1 do
                    local wornItem = ZombieClothes:get(i)
                    local location = wornItem and wornItem:getLocation()
                    if location and _isPantsLocation(location:toString()) then
                        local item = wornItem:getItem()
                        if item then Zombie:removeWornItem(item) end
                    end
                end
            end
        end
    end
    --на всякий случай обновляю графику
    Zombie:resetModel()
    if Zombie.resetModelNextFrame then
        Zombie:resetModelNextFrame()
    end
    -- Rebuild the genital visual after the clothing change; the engine can drop
    -- the dynamically-added penis from the body visuals when itemVisuals change.
    if type(ZomboLewdPenisClothingUpdated) == "function" then
        pcall(ZomboLewdPenisClothingUpdated, Zombie)
    end
end

function ClothHandler.Undress(Character)
    DebugLog.log("[Zombolewd] /ZomboLewdClothHandler/ClothHandler.Undress")    
    DebugLog.log("Undressing...")
    local CharacterClothes = Character:getWornItems()
    local ResultClothes = {}
    --определение предметов для снятия
    if CharacterClothes then
        for i = 1, CharacterClothes:size() do
            local wornItem = CharacterClothes:get(i-1)
            if wornItem then
                DebugLog.log("wornItem found")
                local item = wornItem:getItem()
                local location = wornItem:getLocation()  
                DebugLog.log(string.format("wornItem location %s", tostring(location)))              
                for _, PantLocation in ipairs(ClothHandler.PantsLocation) do
                    if PantLocation == tostring(location) then
                        DebugLog.log(string.format("Try to undress %s (getName), %s (getDisplayName)", tostring(item:getName()), tostring(item:getDisplayName())))                        
                        table.insert(ResultClothes, item)                                           
                    end
                end
            end            
        end
    end
    --Снимаем напрямую (timed action тут не подходит: Undress вызывается из Start
    --анимационной экшн-сцены, и ISUnequipAction встал бы в очередь ЗА ней, сработав
    --только в конце). Зато removeWornItem сам не шлёт OnClothingUpdated, из-за чего
    --ZlPenisHandler не перестраивает визуал и член не появляется — шлём вручную.
    for _, ResultCloth in ipairs(ResultClothes) do
        Character:removeWornItem(ResultCloth)
    end
    if #ResultClothes > 0 then
        triggerEvent("OnClothingUpdated", Character)
    end
    DebugLog.log("Uneqip weapon...")    
    -- u3: remember hands so DressUp can restore weapons after the scene.
    ClothHandler._hands = ClothHandler._hands or {}
    ClothHandler._hands[Character] = {
        Character:getPrimaryHandItem(),
        Character:getSecondaryHandItem(),
    }
    Character:setPrimaryHandItem(nil)
    Character:setSecondaryHandItem(nil)
    return ResultClothes
end

function ClothHandler.DressUp(Character,CharacterClothes)
    DebugLog.log("[Zombolewd] /ZomboLewdClothHandler/ClothHandler.DressUp")
    if #CharacterClothes > 0 then    
        for _, item in ipairs(CharacterClothes) do    
            ISTimedActionQueue.add(ISWearClothing:new(Character, item))
        end
    end
    -- u3: restore hands even when no clothes were removed.
    local hands = ClothHandler._hands and ClothHandler._hands[Character]
    if hands then
        if hands[1] then Character:setPrimaryHandItem(hands[1]) end
        if hands[2] then Character:setSecondaryHandItem(hands[2]) end
        ClothHandler._hands[Character] = nil
    end
end

return ClothHandler


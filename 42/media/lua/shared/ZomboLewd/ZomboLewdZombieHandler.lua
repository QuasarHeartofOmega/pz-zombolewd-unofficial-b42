---@diagnostic disable: unnecessary-if, param-type-mismatch
--кэш зомби pid
local trueID_module = {
    TrueID = {},
    HatFallen = {},
}
local ZombieHandler = {}

-- Идентификация связанного зомби при загрузке.
-- * modData/переменные зомби игра НЕ сохраняет (проверено логом: после загрузки
--   mdSub=nil, subVar=false, инвентарь пуст).
-- * getPersistentOutfitID()/GetZombieID для этого НЕ годятся: в B42 это НЕ id особи,
--   а хэш одежды — `outfitIndex<<16 | variant | femaleBit` (PersistentOutfits.
--   pickOutfitMale/Female). Одинаково одетые зомби получают один и тот же id, а после
--   загрузки вариант переролливается. Лог подтвердил: id связанного зомби (-2142699050)
--   не нашёлся после загрузки.
-- * Единственный надёжный межсессионный признак особи — её КВАДРАТ: связанный зомби
--   неподвижен (useless + knocked down). Поэтому метку пишем в ГЛОБАЛЬНЫЙ modData
--   (он сохраняется) по ключу позиции и ищем зомби на сохранённом квадрате.
-- Значение — снимок внешности + x/y/z.
local ROPE_TYPE = "Base.Rope"

local function _posKeyAt(sx, sy, sz)
    return string.format("p:%d,%d,%d", sx, sy, sz)
end

local function _posKey(zombie)
    return _posKeyAt(math.floor(zombie:getX()), math.floor(zombie:getY()), math.floor(zombie:getZ()))
end

-- Глобальное хранилище меток (создаётся при необходимости).
local function _subduedStore()
    local gd = ModData.getOrCreate("ZomboLewdFramework")
    if not gd.Subdued then gd.Subdued = {} end
    return gd.Subdued
end

-- Снимки для восстановления ПОСЛЕ ЗАГРУЗКИ держим отдельно от "сейв"-хранилища
-- (_subduedStore). Причина: ZlPutRope регулярно перезаписывает метку на текущем
-- квадрате связанного зомби, и если искать по этой же таблице, то ЛЮБОЙ не-связанный
-- зомби, проходящий рядом (±1), находил бы запись и сам превращался в связанного с
-- чужой внешностью. Поэтому:
--   * один раз, при первом обращении после загрузки, копируем сохранённые метки в
--     _restoreQueue и ОЧИЩАЕМ "сейв"-хранилище;
--   * "сейв"-хранилище с этого момента наполняется только текущим состоянием;
--   * поиск при восстановлении идёт ТОЛЬКО по _restoreQueue и строго по квадрату.
local _restoreQueue = nil

local function _loadRestoreQueue()
    local store = _subduedStore()
    local q = {}
    for k, v in pairs(store) do q[k] = v end
    for k in pairs(store) do store[k] = nil end
    _restoreQueue = q
end

-- Вернуть сохранённый снимок, если зомби стоит РОВНО на сохранённом квадрате.
-- Запись "поглощается", чтобы восстановление сработало ровно один раз.
local function _findSubduedEntry(zombie)
    if _restoreQueue == nil then _loadRestoreQueue() end
    local k = _posKey(zombie)
    local v = _restoreQueue[k]
    if v ~= nil then
        _restoreQueue[k] = nil
        return v
    end
    -- Середина сессии: A-Life при каждом сохранении делает dehydrate(world_save)
    -- и тут же rehydrate нового шелла на том же квадрате. Первичная очередь
    -- восстановления к этому моменту уже израсходована, поэтому иначе связь
    -- терялась после первого автосейва (зомби оставался, но развязанным).
    -- ZlPutRope пишет актуальный снимок в "_subduedStore" каждые несколько
    -- секунд, поэтому пробуем взять запись оттуда — строго по тому же квадрату
    -- и с поглощением, чтобы не связать случайного прохожего дважды.
    local store = _subduedStore()
    local live = store[k]
    if live ~= nil then
        store[k] = nil
        DebugLog.log(string.format(
            "[Zombolewd] RestoreSubdued (post-save) at %s", k))
        return live
    end
    return nil
end

-- Верёвка — обычный предмет, который кладём связанному зомби. Пометок на ней нет,
-- и после смерти зомби она остаётся (уезжает в труп как обычный лут).
local function _hasRope(zombie)
    local inv = zombie:getInventory()
    if not inv then return false end
    local items = inv:getItems()
    for i = 0, items:size() - 1 do
        local it = items:get(i)
        if it and it:getFullType() == ROPE_TYPE then return true end
    end
    return false
end

local function _ensureRope(zombie)
    if _hasRope(zombie) then return end
    local inv = zombie:getInventory()
    if inv then inv:AddItem(ROPE_TYPE) end
end

-- HumanVisual зомби (у зомби он есть напрямую, но подстрахуемся дескриптором).
local function _characterHumanVisual(character)
    if not character then return nil end
    if character.getHumanVisual then
        return character:getHumanVisual()
    end
    local desc = character:getDescriptor()
    return desc and desc:getHumanVisual()
end

-- Пенис — динамический «элемент тела» (Zombolewd.PenisN). Его отдельно и
-- идемпотентно пересоздаёт ZlPenisHandler на клиенте по индексу кожи, поэтому в
-- снимок внешности он не входит: иначе сырой addBodyVisualFromItemType мог бы
-- создать скрытый/некорректный дубликат и помешать хендлеру.
local function _isPenisVisual(itemType)
    if not itemType then return false end
    return string.find(string.lower(itemType), "penis", 1, true) ~= nil
end

-- Разбить строку по разделителю (split отсутствует в стандартном Lua).
local function _split(str, sep)
    local out = {}
    if str == nil or str == "" then return out end
    for part in string.gmatch(str .. sep, "(.-)" .. sep) do
        out[#out + 1] = part
    end
    return out
end

-- Одежда у живого зомби рисуется из itemVisuals (isUsingWornItems()==false),
-- поэтому храним не wornItems, а список ItemVisual: тип + визуальные поля.
-- Формат записи: type;clothingItemName;textureChoice;baseTexture;hue;r,g,b;decal
-- B42: IsoDeadBody имеет ТОЛЬКО getItemVisuals(ItemVisuals) (void, 1 арг);
-- безаргументный вызов падает. 1-арг перегрузка есть и у IsoZombie, read-only.
local function _readItemVisuals(character)
    local ivs = ItemVisuals:new()
    character:getItemVisuals(ivs)
    return ivs
end

local function _serializeClothes(character)
    local ivs = _readItemVisuals(character)
    local records, types = {}, {}
    if ivs then
        for i = 0, ivs:size() - 1 do
            local iv = ivs:get(i)
            local t = iv and iv:getItemType()
            if t then
                types[#types + 1] = t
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
    return table.concat(records, "|"), table.concat(types, "|")
end

local function _restoreClothes(character, snap)
    if not snap.clothes and not snap.clothesTypes then return false end
    if not ItemVisual then return false end
    local ivs = character:getItemVisuals()
    if not ivs then return false end

    -- если набор типов не изменился — ничего не трогаем (дорогой пересбор)
    local cur = {}
    for i = 0, ivs:size() - 1 do
        local t = ivs:get(i):getItemType()
        if t then cur[#cur + 1] = t end
    end
    if table.concat(cur, "|") == (snap.clothesTypes or "") then return false end

    ivs:clear()
    for record in string.gmatch((snap.clothes or "") .. "|", "(.-)|") do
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

    -- восстановить wornItems по визуалам: переодеваем существующие предметы,
    -- без setFromItemVisuals (он пересоздаёт предметы → дубли/«already has id»).
    local okC, CH = pcall(require, "ZomboLewd/ZomboLewdClothHandler")
    if okC and CH and CH.SyncWornFromVisuals then
        CH.SyncWornFromVisuals(character, ivs)
    end
    return true
end

-- Содержимое инвентаря — по полным типам предметов (условие/моддат не храним).
local function _serializeInventory(zombie)
    local inv = type(zombie.getInventory) == "function" and zombie:getInventory() or nil
    if not inv then return "" end
    local items = inv:getItems()
    local list = {}
    for i = 0, items:size() - 1 do
        local it = items:get(i)
        if it then list[#list + 1] = it:getFullType() end
    end
    return table.concat(list, "|")
end

local function _restoreInventory(zombie, snap)
    if not snap.inv or snap.inv == "" then return end
    local inv = zombie:getInventory()
    if not inv then return end
    for fullType in string.gmatch(snap.inv, "[^|]+") do
        inv:AddItem(fullType)
    end
end

-- Плоский снимок внешности (только скаляры/строка — гарантированно сериализуется).
local function _captureAppearance(zombie)
    local hv = _characterHumanVisual(zombie)
    local snap = {}
    -- Пол особи: движок/Project A-Life переролливают его при загрузке, а наш
    -- снимок внешности (волосы/кожа/одежда) сам по себе пол не задаёт.
    if type(zombie.isFemale) == "function" then
        local ok, female = pcall(zombie.isFemale, zombie)
        if ok then snap.female = female == true end
    end
    if hv then
        snap.skinIdx = hv:getSkinTextureIndex()
        snap.hair = hv:getHairModel() or ""
        snap.beard = hv:getBeardModel() or ""
        snap.bodyHair = hv:getBodyHairIndex()
        local types = {}
        local bvs = hv:getBodyVisuals()
        if bvs then
            for i = 0, bvs:size() - 1 do
                local iv = bvs:get(i)
                local t = iv and iv:getItemType()
                if t and not _isPenisVisual(t) then types[#types + 1] = t end
            end
        end
        snap.visuals = table.concat(types, "|")
    end
    snap.clothes, snap.clothesTypes = _serializeClothes(zombie)
    snap.inv = _serializeInventory(zombie)
    return snap
end

-- Sets the shell's sex the same way Project A-Life does for its shells.
-- setFemaleEtc() also swaps the body model, so it must run BEFORE we apply the
-- snapshot's skin/hair/clothes; otherwise the model rebuild can overwrite them.
local function _restoreFemale(zombie, female)
    if female == nil then return false end
    if type(zombie.isFemale) == "function" then
        local ok, current = pcall(zombie.isFemale, zombie)
        if ok and current == female then return false end
    end
    if type(zombie.setFemaleEtc) == "function" then
        local ok = pcall(zombie.setFemaleEtc, zombie, female)
        if ok then return true end
    end
    if type(zombie.setFemale) == "function" then
        local ok = pcall(zombie.setFemale, zombie, female)
        if ok then return true end
    end
    return false
end

-- Восстанавливает внешность из сохранённого снимка, только если она отличается.
-- Возвращает true, если что-то было изменено (тогда нужен пересбор модели).
local function _restoreAppearance(zombie, snap)
    if type(snap) ~= "table" then return false end
    local changed = false
    -- Пол — первым: он может подменить HumanVisual/модель тела.
    if snap.female ~= nil and _restoreFemale(zombie, snap.female) then
        changed = true
    end
    local hv = _characterHumanVisual(zombie)
    if not hv then return changed end
    if snap.skinIdx and snap.skinIdx >= 0 and hv:getSkinTextureIndex() ~= snap.skinIdx then
        hv:setSkinTextureIndex(snap.skinIdx)
        changed = true
    end
    if snap.hair and snap.hair ~= "" and hv:getHairModel() ~= snap.hair then
        hv:setHairModel(snap.hair)
        changed = true
    end
    if snap.beard and snap.beard ~= "" and hv:getBeardModel() ~= snap.beard then
        hv:setBeardModel(snap.beard)
        changed = true
    end
    if snap.bodyHair and hv:getBodyHairIndex() ~= snap.bodyHair then
        hv:setBodyHairIndex(snap.bodyHair)
        changed = true
    end
    if snap.visuals and snap.visuals ~= "" then
        for itemType in string.gmatch(snap.visuals, "[^|]+") do
            if not _isPenisVisual(itemType) and not hv:hasBodyVisualFromItemType(itemType) then
                hv:addBodyVisualFromItemType(itemType)
                changed = true
            end
        end
    end
    -- одежда (itemVisuals); восстанавливается только если набор типов разошёлся
    if _restoreClothes(zombie, snap) then
        changed = true
    end
    -- Правки человеко-визуала не отображаются без пересбора модели.
    if changed and zombie and zombie.resetModelNextFrame then
        zombie:resetModelNextFrame()
    end
    return changed
end

-- Связывает "сущность" зомби: кладёт в инвентарь обычную верёвку (без пометок) и
-- сохраняет метку для загрузки (квадрат + снимок внешности) в глобальный modData.
-- Вызывается при связывании и после анимаций, которые двигают связанного зомби.
-- Персистентность — только серверная (SP/выделенный сервер): на MP-клиенте
-- глобальный modData не трогаем, иначе метка «поглотится» на клиенте.
local function ZlPutRope(zombie)
    if isClient() then return end
    local sub = _subduedStore()
    local snap = _captureAppearance(zombie) or {}
    snap.x, snap.y, snap.z = zombie:getX(), zombie:getY(), zombie:getZ()
    local md = zombie:getModData()
    local key = _posKey(zombie)
    if md.zomboLewdPosKey and md.zomboLewdPosKey ~= key then
        sub[md.zomboLewdPosKey] = nil
    end
    md.zomboLewdPosKey = key
    sub[key] = snap
    _ensureRope(zombie)
end
ZombieHandler.ZlPutRope = ZlPutRope

-- Снимает метку связанного зомби. Верёвку не трогаем — после смерти она остаётся
-- в трупе как обычный лут.
local function _clearSubdued(zombie)
    local md = zombie:getModData()
    if isClient() then
        md.zomboLewdPosKey = nil
        return
    end
    local sub = _subduedStore()
    if md.zomboLewdPosKey then
        sub[md.zomboLewdPosKey] = nil
        md.zomboLewdPosKey = nil
    end
    sub[_posKey(zombie)] = nil
end
ZombieHandler.ClearSubdued = _clearSubdued

--- u7 (problem 5): публичный СНИМОК внешности — тот же плоский снимок, который
-- персистентность использует для восстановления после загрузки (пол, кожа,
-- волосы, body-визуалы, одежда, инвентарь). Нужен некро-сцене:
-- IsoDeadBody:reanimate() создаёт НОВЫЙ зомби со СЛУЧАЙНЫМ видом, поэтому
-- снимок обязан быть снят ДО reanimate и применён ПОСЛЕ.
-- Возвращает nil, если движок отказался (бросать наружу не может).
function ZombieHandler.CaptureAppearance(character)
    if character == nil then return nil end
    local ok, snap = pcall(_captureAppearance, character)
    if ok and type(snap) == "table" then return snap end
    return nil
end

--- u7 (problem 8): переложить ОДНУ верёвку (Base.Rope) из инвентаря цели в
-- инвентарь игрока — то, чем «Развязать» возвращает верёвку, положенную
-- _ensureRope при связывании. Вызывать ТОЛЬКО там, где мир авторитетен
-- (одиночная игра / выделенный сервер): на MP-клиенте инвентарь зомби — зеркало,
-- удаление предмета оттуда рассинхронизировало бы и задуплило его.
-- Возвращает переданный предмет или nil.
function ZombieHandler.TakeRopeFrom(zombie, player)
    if zombie == nil or player == nil then return nil end
    if type(zombie.getInventory) ~= "function" then return nil end
    local inv = zombie:getInventory()
    if inv == nil or type(inv.Remove) ~= "function" then return nil end
    local rope = nil
    local items = inv:getItems()
    if items then
        for i = 0, items:size() - 1 do
            local it = items:get(i)
            if it ~= nil and it:getFullType() == ROPE_TYPE then
                rope = it
                break
            end
        end
    end
    if rope == nil then return nil end
    local target = type(player.getInventory) == "function" and player:getInventory() or nil
    if target == nil then return nil end
    inv:Remove(rope)                      -- B42: void, результат НЕ проверяем
    local added = target:AddItem(rope)    -- B42: InventoryItem или nil
    if added == nil then
        inv:AddItem(rope)                 -- лучше вернуть цели, чем потерять
        return nil
    end
    return rope
end

--- Публично: обновить метку связанного зомби — квадрат (+внешность, +верёвка).
-- Вызывать после анимаций, которые двигают связанного зомби, чтобы сохранённая
-- позиция (используется как ключ при загрузке) совпала с фактической.
-- В мультиплеере персистентность серверная: клиент лишь просит сервер обновить метку.
function ZombieHandler.UpdateSubdued(zombie)
    if not zombie then return end
    if isClient() then
        sendClientCommand(getPlayer(), ZomboLewdConfig.CommandName, "UpdateSubdued",
            { id = zombie:getOnlineID() })
        return
    end
    if not (zombie:getVariableBoolean("isSubdued") or zombie:getModData().isSubdued) then
        return
    end
    ZlPutRope(zombie)
end

-- сколько миллисекунд ждать перед повторной попыткой "уложить" зомби,
-- который вдруг снова встал. Обычный связанный (passive) зомби этого
-- пути вообще не проходит — он остаётся лежать без постоянных апдейтов.
local REAPPLY_COOLDOWN_MS = 4000

-- u4: FindByOnlineId cache. A full getZombieList() scan ran on every call
-- (several callers hit it every tick). TTL is 1 s and every hit is validated:
-- the zombie must still exist in the world and, for A-Life shells, the
-- uid+generation identity must still match (scrubShell/recoverShell replace it).
local findCache = {}
local FIND_TTL = 1000

local function findCacheCompat()
    local compat = _G.ZLCompat
    if type(compat) == "table" and type(compat.cacheFresh) == "function"
            and type(compat.sameIdentity) == "function" then
        return compat
    end
    local ok, mod = pcall(require, "ZomboLewd/ZLCompat")
    if ok and type(mod) == "table" and type(mod.cacheFresh) == "function"
            and type(mod.sameIdentity) == "function" then
        return mod
    end
    return nil
end

local function findCacheEntryFresh(entry, now, compat)
    if compat ~= nil then return compat.cacheFresh(entry, now, FIND_TTL) == true end
    return (now - (tonumber(entry.at) or 0)) < FIND_TTL
end

local function findCacheSameIdentity(entry, md, compat)
    if compat ~= nil then
        return compat.sameIdentity(entry.uid, entry.gen, md.ProjectALifeUID, md.ProjectALifeGeneration) == true
    end
    return entry.uid == md.ProjectALifeUID and entry.gen == md.ProjectALifeGeneration
end

local function findCacheAlive(z)
    if z == nil then return false end
    if type(z.isExistInTheWorld) == "function" then
        local ok, inWorld = pcall(z.isExistInTheWorld, z)
        if not ok or inWorld ~= true then return false end
    end
    if type(z.getCurrentSquare) == "function" then
        local ok, sq = pcall(z.getCurrentSquare, z)
        if not ok or sq == nil then return false end
    end
    return true
end

--- Найти зомби по его сетевому id (работает и на клиенте, и на сервере).
function ZombieHandler.FindByOnlineId(id)
    if not id then return nil end
    local now = getTimestampMs()
    local compat = findCacheCompat()
    local entry = findCache[id]
    if entry ~= nil then
        local zombie = entry.zombie
        if zombie ~= nil and findCacheEntryFresh(entry, now, compat) and findCacheAlive(zombie) then
            -- u6: pooled IsoZombie objects can be recycled without OnZombieDead
            -- (streaming); the cached object must still carry the requested id.
            local okId, zid = pcall(zombie.getOnlineID, zombie)
            if not okId or zid ~= id then findCache[id] = nil; return nil end
            local okMd, md = pcall(zombie.getModData, zombie)
            if okMd and type(md) == "table" and findCacheSameIdentity(entry, md, compat) then
                return zombie
            end
        end
        findCache[id] = nil
    end

    local zombieList = getCell():getZombieList()
    if not zombieList then return nil end
    for i = 0, zombieList:size() - 1 do
        local z = zombieList:get(i)
        if z:getOnlineID() == id then
            local okMd, md = pcall(z.getModData, z)
            local uid, gen = nil, nil
            if okMd and type(md) == "table" then
                uid, gen = md.ProjectALifeUID, md.ProjectALifeGeneration
            end
            if findCache[id] == nil then
                local n = 0
                for _ in pairs(findCache) do n = n + 1 end
                if n >= 256 then findCache = {} end
            end
            findCache[id] = { zombie = z, at = now, uid = uid, gen = gen }
            return z
        end
    end
    return nil
end

-- u4: drop the cache entry on death so a recycled online id cannot resolve to
-- the stale object; existence/identity are re-validated on every hit anyway.
if type(Events) == "table" and Events.OnZombieDead ~= nil
        and type(Events.OnZombieDead.Add) == "function" then
    Events.OnZombieDead.Add(function(z)
        if z ~= nil and z.getOnlineID ~= nil then
            local okId, zid = pcall(z.getOnlineID, z)
            if okId and zid ~= nil then findCache[zid] = nil end
        end
    end)
end

--- Полностью "выключает" зомби: он лежит на спине и не требует
-- постоянных обновлений из OnZombieUpdate.
-- @param zombie IsoZombie
function ZombieHandler.ForceSubdue(zombie)
    if zombie == nil then return end
    if type(zombie.isDead) == "function" and zombie:isDead() then return end
    -- u7 (problem 11, dup b): the corpse guard must NOT depend on the
    -- client-only global _G.ZomboLewdProjectAlife — a dedicated server never
    -- sees it, so the same body passed the guard there but not on the client.
    -- One shared predicate now (ZLCore over ZLCompat.isDeadShell); the old
    -- global path remains only as a fallback when ZLCore is somehow absent.
    local core = _G.ZLCore
    if core ~= nil and type(core.isDeadShell) == "function" then
        if core.isDeadShell(zombie) then
            return
        end
    else
        local GuardCompat = _G.ZomboLewdProjectAlife
        if GuardCompat ~= nil and type(GuardCompat.isCorpse) == "function" and GuardCompat.isCorpse(zombie) then
            return
        end
    end
    local modData = zombie:getModData()

    -- чтобы не раздевать уже раздетых
    if not zombie:getVariableBoolean("isSubdued") then
        local ok, ZomboLewd = pcall(require, "ZomboLewd/ZomboLewd")
        if ok and ZomboLewd and ZomboLewd.ClothHandler then
            local opts = PZAPI and PZAPI.ModOptions and PZAPI.ModOptions:getOptions("ZomboLewdFramework")
            if opts then
                ZomboLewd.ClothHandler.UndressZombie(zombie, opts:getOption("Cbox_ZUndress"):getValue())
            end
        end
    end

    zombie:setVariable("isSubdued", true)
    modData.isSubdued = true
    modData.zomboLewdSubdueAt = getTimestampMs()

    -- A-Life NPC: держим шелл лежащим, пока его не развяжут (иначе A-Life
    -- watchdog поднимет его, и он будет стоять неподвижно). Вызывается и при
    -- восстановлении связи после загрузки, поэтому freeze переживает save/load.
    local Compat = _G.ZomboLewdProjectAlife
    if Compat and type(Compat.keepDown) == "function" then Compat.keepDown(zombie) end

    -- физически "инертный" зомби: не ходит, не встаёт, лежит.
    -- setUseless(true) полностью глушит ИИ, setAlwaysKnockedDown(true) не даёт ему подняться.
    zombie:setUseless(true)
    -- zombie:setFakeDead(true) --должен держать зомби неподвижным, но по факту убивает
    zombie:setAlwaysKnockedDown(true)
    zombie:setKnockedDown(true)
    zombie:setBumpType("onback")
    zombie:getEmitter():stopAll()
    if zombie:getPathFindBehavior2() then
        zombie:getPathFindBehavior2():cancel()
    end
    zombie:setPath2(nil)

    ZlPutRope(zombie)
end

--- Проверка физического состояния "лежит и не двигается".
-- isUseless() НЕ подходит как признак: A-Life держит свои шеллы useless всё
-- время, и поднятый шелл считался бы "passive", из-за чего повторное укладывание
-- не срабатывало (зомби вставал и замирал). Проверяем именно лежачее состояние.
local function _isPassive(zombie)
    return zombie:getVariableBoolean("isSubdued")
        and (zombie:isProne() or zombie:isKnockedDown())
end

--- Публично: связывание через общее ядро (u7, проблема 11).
-- В мультиплеере клиент отправляет команду (сервер прогонит тот же ZLCore);
-- в одиночной игре серверных команд нет, поэтому тот же самый ZLCore.subdue
-- выполняется напрямую — гейты и эскалация идентичны MP.
-- opts.maintain = служебное повторное удержание, эскалацию не делает никогда.
function ZombieHandler.Subdue(zombie, consensual, opts)
    local maintain = (type(opts) == "table" and opts.maintain) or nil
    if isClient() then
        sendClientCommand(getPlayer(), ZomboLewdConfig.CommandName, "Subdue",
            { id = zombie:getOnlineID(),
              consensual = consensual == true or nil,
              maintain = maintain })
    else
        local core = _G.ZLCore
        if core ~= nil and type(core.subdue) == "function" then
            -- getPlayer() is nil on a dedicated server; ZLCore then applies
            -- exactly the old direct-ForceSubdue semantics (no reach probe,
            -- no escalation for maintenance calls).
            core.subdue(getPlayer(), zombie, consensual, { maintain = maintain })
        else
            ZombieHandler.ForceSubdue(zombie)
        end
    end
end

--- Признак «цель связана» — переменная ИЛИ modData (зеркало сервера в MP).
-- u7 (problem 8): общий помощник, чтобы «Развязать» не изобретал свою проверку.
function ZombieHandler.IsTied(zombie)
    if zombie == nil then return false end
    if type(zombie.getVariableBoolean) == "function"
            and zombie:getVariableBoolean("isSubdued") then return true end
    local md = type(zombie.getModData) == "function" and zombie:getModData() or nil
    return type(md) == "table" and md.isSubdued == true
end

--- Освобождение зомби (отмена связывания) — то же ядро, что и в MP-команде.
-- u7 (problem 8): возвращает признак «release реально исполнен/отправлен», чтобы
-- вызывающий (пункт меню «Развязать») мог показать отказ. В MP это «команда
-- отправлена»: гейт и изъятие верёвки исполняет сервер.
-- opts.untie = явное развязывание игроком: верёвка, положенная _ensureRope,
-- возвращается игроку (в SP здесь, в MP — на сервере, см. ServerCommands.Release).
function ZombieHandler.Release(zombie, opts)
    local untie = type(opts) == "table" and opts.untie == true
    if isClient() then
        sendClientCommand(getPlayer(), ZomboLewdConfig.CommandName, "Release",
            { id = zombie:getOnlineID(), untie = untie or nil })
        return true
    end
    -- Состояние «связан» читаем ДО release: ForceRelease его стирает.
    local wasTied = untie and ZombieHandler.IsTied(zombie) or false
    local ok
    local core = _G.ZLCore
    if core ~= nil and type(core.release) == "function" then
        ok = core.release(getPlayer(), zombie)
    else
        ZombieHandler.ForceRelease(zombie)
        ok = true
    end
    -- Здесь мир авторитетен (одиночная игра / выделенный сервер), поэтому
    -- изъятие предмета безопасно: на MP-клиенте ветка выше его не делает.
    if ok and wasTied then ZombieHandler.TakeRopeFrom(zombie, getPlayer()) end
    return ok
end

--- Авторитетное освобождение (вызывается на сервере / в одиночной игре).
function ZombieHandler.ForceRelease(zombie)
    zombie:setVariable("isSubdued", false)
    zombie:getModData().isSubdued = false
    zombie:setUseless(false)
    zombie:setFakeDead(false)
    zombie:setAlwaysKnockedDown(false)
    -- снять bump-состояние как в ванильной игре: зомби встаёт и уходит
    zombie:setVariable("BumpDone", true)
    zombie:setVariable("BumpFall", false)
    zombie:knockDown(false)
    pcall(zombie.setBumpType, zombie, "")
    if type(zombie.resetModelNextFrame) == "function" then zombie:resetModelNextFrame() end

    -- развязываем A-Life NPC: снимаем постоянный freeze, отдаём шелл обратно
    local Compat = _G.ZomboLewdProjectAlife
    if Compat and type(Compat.release) == "function" then Compat.release(zombie) end

    _clearSubdued(zombie)
end

--не даёт вставить связанным зомби
local function _ZLOnZombieUpdate(zombie)
    -- u7 (problem 11, hypothesis a CONFIRMED): isServer() is TRUE in
    -- single-player (SP is the embedded server), so the old unconditional
    -- isServer() early-return killed the re-apply loop in SP entirely:
    -- a tied zombie that stood up was never re-tied, unlike MP where the
    -- client runs this handler and sends the Subdue command. Now the handler
    -- skips ONLY the dedicated server — detected by the absent local player
    -- (getPlayer() returns nil on a dedicated server, both there and on MP
    -- clients it returns the local player; MP clients also have isServer()
    -- false). On a dedicated server the hold keeps working as before through
    -- the client-driven Subdue commands.
    if isServer() and getPlayer() == nil then return end
    if zombie:getVariableBoolean("AnimInProgress") then
        return
    end

    -- Восстановление меток после загрузки живёт в server/ZomboLewd/
    -- ZomboLewdSubduedPersistence.lua (сервер авторитетен, MP-клиенты в глобальный
    -- modData не пишут). Здесь — только удержание уже связанного зомби.
    if not zombie:getVariableBoolean("isSubdued") then
        return
    end

    -- u2: MustDie is a REQUEST. Only the completion handler in ApplyBasicTraits may kill,
    -- gated by ZLCompat.mayDrain. Executing it here killed targets on aborted scenes.
    if zombie:getVariableBoolean("MustDie") then
        return
    end

    -- Связанный зомби: если он и так лежит — не делаем ничего.
    -- Повторно "укладываем" только когда что-то его подняло из
    -- passive-состояния, и не чаще одного раза в REAPPLY_COOLDOWN_MS.
    if _isPassive(zombie) then
        return
    end
    local md = zombie:getModData()
    local now = getTimestampMs()
    if now - (md.zomboLewdSubdueAt or 0) >= REAPPLY_COOLDOWN_MS then
        -- ставим метку и на клиенте, чтобы не слать команду каждый тик
        md.zomboLewdSubdueAt = now
        -- u7: maintenance re-apply, never a fresh provocation (consensual
        -- tie-ups would otherwise lose reputation again in SP and MP).
        ZombieHandler.Subdue(zombie, nil, { maintain = true })
    end
end


function GetZombieID (zombie)
    -- retrieve zombie pID
    local pID = zombie:getPersistentOutfitID()

    -- if zombie is not yet initialized by the game, force it to be initialized so no issues can arise from unset zombies
    if pID == 0 then
        zombie:dressInRandomOutfit()
        pID = zombie:getPersistentOutfitID()
    end

    -- verify if trueID is cached
    local found = trueID_module.TrueID[pID] and pID or trueID_module.HatFallen[pID]
    if found then
        return found
    end

    -- transform the pID into bits
    local bits = string.split(string.reverse(Long.toUnsignedString(pID, 2)), "")
    while #bits < 16 do bits[#bits+1] = "0" end

    -- trueID
    bits[16] = "0"
    local trueID = Long.parseUnsignedLong(string.reverse(table.concat(bits, "")), 2)
    trueID_module.TrueID[trueID] = true

    -- hatFallenID
    bits[16] = "1"
    trueID_module.HatFallen[Long.parseUnsignedLong(string.reverse(table.concat(bits, "")), 2)] = trueID

    return trueID
end

-- Публичные помощники персистентности (используются серверным модулем
-- ZomboLewdSubduedPersistence). Клиент их не вызывает.
--загрузка связанных зомби при старте игры
function ZombieHandler.InitSubdued()
    _subduedStore()
end

-- Снимок по позиции зомби (поглощает запись).
function ZombieHandler.FindSubduedEntry(zombie)
    return _findSubduedEntry(zombie)
end

-- Восстановить внешность зомби из снимка.
function ZombieHandler.RestoreAppearance(zombie, snap)
    _restoreAppearance(zombie, snap)
end

-- Восстановить содержимое инвентаря зомби из снимка (один раз).
function ZombieHandler.RestoreInventory(zombie, snap)
    _restoreInventory(zombie, snap)
end

Events.OnZombieUpdate.Add(_ZLOnZombieUpdate)

return ZombieHandler

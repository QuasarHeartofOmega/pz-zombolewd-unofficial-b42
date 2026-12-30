---@diagnostic disable: unnecessary-if
--- Серверная персистентность связанных зомби (одиночная игра + выделенный сервер).
--
-- Почему именно здесь:
--  * клиентские lua не грузятся на выделенном сервере, а серверные грузятся и в SP,
--    и на выделенном сервере, но НЕ на MP-клиенте;
--  * глобальный modData — серверный, поэтому метки в нём должен писать только сервер,
--    иначе клиент «поглотит» запись у себя и она исчезнет.
--
-- Связывание/внешность зомби неподвижны (useless + knocked down), поэтому метка
-- пишется по КВАДРАТУ, а после загрузки зомби ищется на том же квадрате (±1).
--
-- Важно: при загрузке игра вызывает IsoZombie.useDescriptor(), который делает
-- humanVisual.clear() и копирует визуал из дескриптора — наши правки внешности
-- стираются (та же беда, из-за которой ZlPenisHandler ждёт 5 тиков и добавляет
-- пенис повторно). Поэтому снимок держим в памяти и переприменяем: часто первые
-- секунды после восстановления и затем при каждом плановом обновлении метки.
local ZombieHandler = require("ZomboLewd/ZomboLewdZombieHandler")

local REFRESH_MS = 5000
local RESTORE_MS = 6000

-- zombieId -> { snap = table, burstUntil = timestamp }
local pending = {}

local function _pendingKey(zombie)
    return zombie:getID()
end

local function onInitGlobalModData()
    ZombieHandler.InitSubdued()
end

local function onZombieUpdate(zombie)
    if isClient() then return end
    if zombie:getVariableBoolean("AnimInProgress") then return end

    local key = _pendingKey(zombie)
    local md = zombie:getModData()

    -- Позиционный поиск имеет смысл только на ПЕРВОМ апдейте особи после загрузки:
    -- тогда её квадрат совпадает с сохранённым. Для уже "виденных" (бродячих) зомби
    -- поиск не делаем — иначе прохожие возле связанного "становились" связанными.
    local firstSight = not md.zomboLewdSeen
    if firstSight then md.zomboLewdSeen = true end
    -- u3: on a dedicated server the client A-Life compat module does not exist,
    -- so keepDown never runs. Refresh the lease here, throttled (~every 2 s),
    -- so the A-Life watchdog does not stand subdued NPC shells up.
    if md.isSubdued == true
            and (md.ProjectALifeOwned == true or type(md.ProjectALifeUID) == "string") then
        local zlNow = getTimestampMs()
        if (md.ProjectALifeDragUntilMs or 0) < zlNow + 2000 then
            md.ProjectALifeDragUntilMs = zlNow + 4000
            md.ProjectALifeGroundRecoveryUntilMs = zlNow + 4000
            md.ProjectALifeDownedUntilMs = zlNow + 4000
        end
    end

    if not zombie:getVariableBoolean("isSubdued") then
        pending[key] = nil
        if firstSight then
            local entry = ZombieHandler.FindSubduedEntry(zombie)
            if entry ~= nil then
                -- сначала вернуть сохранённую внешность, потом связывать:
                -- ForceSubdue перезапишет снимок текущим видом, порядок важен.
                pending[key] = { snap = entry, burstUntil = getTimestampMs() + RESTORE_MS }
                ZombieHandler.RestoreAppearance(zombie, entry)
                ZombieHandler.RestoreInventory(zombie, entry)
                DebugLog.log(string.format(
                    "[Zombolewd] RestoreSubdued zombie %d hair=%s skin=%d female=%s",
                    zombie:getID(), tostring(entry.hair), entry.skinIdx or -1,
                    tostring(entry.female)))
                -- u7: post-load restore is a pure state re-bind, never a fresh
                -- provocation — it must not touch A-Life reputation in SP.
                ZombieHandler.Subdue(zombie, nil, { maintain = true })
            end
        end
        return
    end

    local p = pending[key]
    local now = getTimestampMs()

    -- Пока модель может переинициализироваться — переприменяем каждый апдейт.
    if p and now < p.burstUntil then
        ZombieHandler.RestoreAppearance(zombie, p.snap)
    end

    -- периодически обновляем снимок внешности/позиции
    if not md.zomboLewdAppSnapAt or now - md.zomboLewdAppSnapAt >= REFRESH_MS then
        md.zomboLewdAppSnapAt = now
        if p then
            ZombieHandler.RestoreAppearance(zombie, p.snap)
        end
        ZombieHandler.ZlPutRope(zombie)
    end
end

local function onZombieDead(zombie)
    -- снимаем метку, чтобы труп не "восстановился" при следующей загрузке.
    -- верёвку не трогаем — она остаётся в трупе как обычный лут.
    pending[_pendingKey(zombie)] = nil
    ZombieHandler.ClearSubdued(zombie)
end

Events.OnInitGlobalModData.Add(onInitGlobalModData)
Events.OnZombieUpdate.Add(onZombieUpdate)
Events.OnZombieDead.Add(onZombieDead)
